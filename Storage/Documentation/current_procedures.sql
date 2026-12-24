-- Текущие определения, выгруженные из PostgreSQL через pg_get_functiondef.
-- Справочный снимок: не подключать как миграцию и не редактировать вручную.
-- Обновить: python Storage/Documentation/export_current_procedures.py
-- Всего: 72 процедур, 11 функции.

-- ===== auth_api =====

-- Назначение: Получить данные для входа.
-- Как работает: Ищет пользователя по логину и возвращает хеш пароля для проверки на веб-сервере.
CREATE OR REPLACE PROCEDURE auth_api.get_login_data(IN p_login text, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  SELECT jsonb_build_object('id',id,'login',login,'name',name,'passwordHash',password_hash,'createdAt',
    created_at) INTO result
    FROM users
    WHERE login=lower(trim(p_login));
END
$procedure$;

-- Назначение: Получить профиль пользователя.
-- Как работает: Читает пользователя по идентификатору и формирует ответ без хеша пароля.
CREATE OR REPLACE PROCEDURE auth_api.get_profile(IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  SELECT jsonb_build_object('id',id,'login',login,'name',name,'createdAt',created_at) INTO result
    FROM users
    WHERE id=p_actor_user_id;
  IF result IS NULL THEN
    RAISE EXCEPTION 'User not found' USING ERRCODE='P0002';
  END IF;
END
$procedure$;

-- Назначение: Зарегистрировать учётную запись.
-- Как работает: Проверяет входные данные, создаёт пользователя с готовым хешем пароля и возвращает его профиль.
CREATE OR REPLACE PROCEDURE auth_api.register_user(
  IN p_login text,
  IN p_name text,
  IN p_password_hash text,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  u users%ROWTYPE;
BEGIN
  IF length(trim(p_login)) NOT BETWEEN 3 AND 30 OR length(trim(p_name)) NOT BETWEEN 1 AND 30
    OR length(p_password_hash)<20 THEN
    RAISE EXCEPTION 'Invalid registration data' USING ERRCODE='22023';
  END IF;
  INSERT INTO users(login,name,password_hash,created_at)
    VALUES(lower(trim(p_login)),trim(p_name),p_password_hash,CURRENT_TIMESTAMP)
    RETURNING * INTO u;
  result:=jsonb_build_object('id',u.id,'login',u.login,'name',u.name,'createdAt',u.created_at);
END
$procedure$;

-- ===== game_api =====

-- Назначение: Создать комнату и назначить хоста.
-- Как работает: Проверяет пользователя, вместимость и таймеры; создаёт комнату и первое место. Перегрузка с признаком приватности может создать закрытую комнату.
CREATE OR REPLACE PROCEDURE game_api.create_game(
  IN p_actor_user_id bigint,
  IN p_max_players smallint,
  IN p_action_seconds integer,
  IN p_reaction_seconds integer,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  gid bigint;
  code text;
  pid bigint;
BEGIN
  IF p_max_players NOT BETWEEN 4 AND 7 OR p_action_seconds NOT BETWEEN 1 AND 3600 OR p_reaction_seconds NOT BETWEEN 1
    AND 3600 OR NOT EXISTS(SELECT 1 FROM users WHERE id=p_actor_user_id) THEN
    RAISE EXCEPTION 'Invalid game data or timer configuration' USING ERRCODE='22023';
  END IF;
  LOOP
    SELECT string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789',(floor(random()*32)+1)::integer,1),'') INTO code
      FROM generate_series(1,6);
    EXIT WHEN NOT EXISTS(SELECT 1 FROM game_sessions WHERE join_code=code);
  END LOOP;
  INSERT INTO game_sessions(host_user_id,join_code,status,player_count,max_players,turn_duration_seconds,
    reaction_duration_seconds,ruleset_code,created_at)
    VALUES(p_actor_user_id,code,'Waiting',1,p_max_players,p_action_seconds,p_reaction_seconds,'base',CURRENT_TIMESTAMP)
    RETURNING id INTO gid;
  INSERT INTO player_sessions(game_id,user_id,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted,
    is_active,joined_at)
    VALUES(gid,p_actor_user_id,1,4,0,false,false,true,CURRENT_TIMESTAMP)
    RETURNING id INTO pid;
  result:=jsonb_build_object('gameId',gid,'playerId',pid,'joinCode',code,'status','waiting','playerCount',1,'maxPlayers',
    p_max_players);
END
$procedure$;

-- Назначение: Создать комнату и назначить хоста.
-- Как работает: Проверяет пользователя, вместимость и таймеры; создаёт комнату и первое место. Перегрузка с признаком приватности может создать закрытую комнату.
CREATE OR REPLACE PROCEDURE game_api.create_game(
  IN p_actor_user_id bigint,
  IN p_max_players smallint,
  IN p_action_seconds integer,
  IN p_reaction_seconds integer,
  IN p_private boolean,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  code text;
  bytes bytea;
  alphabet constant text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
BEGIN
  CALL game_api.create_game(p_actor_user_id,p_max_players,p_action_seconds,p_reaction_seconds,result);
  IF coalesce(p_private,false) THEN
    LOOP
      bytes:=decode(replace(gen_random_uuid()::text,'-',''),'hex');
      SELECT string_agg(substr(alphabet,(get_byte(bytes,i) & 31)+1,1),'') INTO code
        FROM generate_series(0,5) i;
      BEGIN
        UPDATE game_sessions
          SET is_private=true,join_code=code
          WHERE id=(result->>'gameId')::bigint;
        EXIT;
      EXCEPTION WHEN unique_violation THEN -- Generate another code if it is already in use. END;
      END LOOP;
      result:=result || jsonb_build_object('joinCode',code);
    END IF;
    result:=result || jsonb_build_object('isPrivate',coalesce(p_private,false));
  END
$procedure$;

-- Назначение: Сбросить лишние карты после хода.
-- Как работает: Проверяет фазу и точное число выбранных карт, сбрасывает их и передаёт ход следующему игроку.
CREATE OR REPLACE PROCEDURE game_api.discard_cards(
  IN p_game_id bigint,
  IN p_actor_user_id bigint,
  IN p_card_instance_ids bigint[],
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  actor bigint;
  tid bigint;
  required_count integer;
BEGIN
  PERFORM 1
    FROM game_sessions
    WHERE id=p_game_id AND status='Active' FOR UPDATE;
  actor:=game_internal.require_player(p_game_id,p_actor_user_id);
  tid:=game_internal.current_turn_id(p_game_id);
  IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase='Discard'
    AND deadline_at>CURRENT_TIMESTAMP) THEN
    RAISE EXCEPTION 'Not discard phase' USING ERRCODE='P0001';
  END IF;
  SELECT greatest(0,count(*)-7) INTO required_count
    FROM card_instances
    WHERE holder_player_id=actor AND location='Hand';
  IF coalesce(array_length(p_card_instance_ids,1),0)<>required_count THEN
    RAISE EXCEPTION 'Wrong discard count' USING ERRCODE='22023';
  END IF;
  CALL game_internal.discard_selected_cards(p_game_id,actor,p_card_instance_ids);
  CALL game_internal.finish_turn(p_game_id,tid);
  result:=jsonb_build_object('gameId',p_game_id,'turnId',tid,'discarded',required_count);
END
$procedure$;

-- Назначение: Запросить завершение текущего хода.
-- Как работает: Проверяет действующего игрока, отмечает конец хода; ждёт реакции или переводит в сброс/следующий ход.
CREATE OR REPLACE PROCEDURE game_api.end_turn(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  actor bigint;
  tid bigint;
  excess integer;
BEGIN
  PERFORM 1
    FROM game_sessions
    WHERE id=p_game_id AND status='Active' FOR UPDATE;
  actor:=game_internal.require_player(p_game_id,p_actor_user_id);
  tid:=game_internal.current_turn_id(p_game_id);
  IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND (phase='WaitingReaction' OR (phase='Play'
    AND deadline_at>CURRENT_TIMESTAMP))) THEN
    RAISE EXCEPTION 'Not current turn' USING ERRCODE='P0001';
  END IF;
  CALL game_internal.request_turn_end(p_game_id,tid);
  SELECT greatest(0,count(*)-7) INTO excess
    FROM card_instances
    WHERE holder_player_id=actor AND location='Hand';
  IF NOT EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id AND status IN('Pending','Active')) AND excess=0 THEN
    CALL game_internal.finish_turn(p_game_id,tid);
  END IF;
  result:=jsonb_build_object('gameId',p_game_id,'turnId',tid,'pendingReactions',EXISTS(SELECT 1 FROM pending_decisions
    WHERE game_id=p_game_id AND status IN('Pending','Active')),'discardRequired',excess);
END
$procedure$;

-- Назначение: Найти комнату по коду приглашения.
-- Как работает: Ищет ожидающую партию с заданным кодом и возвращает её данные.
CREATE OR REPLACE PROCEDURE game_api.find_game_by_code(IN p_join_code character varying, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  SELECT jsonb_build_object('gameId',gs.id,'joinCode',gs.join_code,'status',lower(gs.status),'hostUserId',gs.host_user_id,
    'hostName',u.name,'playerCount',gs.player_count,'maxPlayers',gs.max_players) INTO result
    FROM game_sessions gs
    JOIN users u ON u.id=gs.host_user_id
    WHERE gs.join_code=upper(trim(p_join_code));
END
$procedure$;

-- Назначение: Получить итог завершённой партии.
-- Как работает: Проверяет участие и возвращает сохранённый результат с итоговыми очками и ролями.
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

-- Назначение: Получить состояние партии для участника.
-- Как работает: Проверяет участие, строит приватный снимок и добавляет версию и серверные отметки времени.
CREATE OR REPLACE PROCEDURE game_api.get_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  version bigint;
  private_room boolean;
  changed_at timestamptz;
  response_seconds integer;
BEGIN
  SELECT state_version,is_private,state_changed_at INTO version,private_room,changed_at
    FROM game_sessions
    WHERE id=p_game_id FOR SHARE;
  CALL game_internal.get_state_snapshot(p_game_id,p_actor_user_id,result);
  IF result->'publicEffect'->>'status'='active' THEN
    SELECT greatest(0,ceil(extract(epoch FROM deadline_at-CURRENT_TIMESTAMP)))::integer INTO response_seconds
      FROM pending_decisions
      WHERE game_id=p_game_id AND effect_id=(result->'publicEffect'->>'effectId')::bigint AND status='Active'
      ORDER BY queue_position
      LIMIT 1;
    result:=jsonb_set(result,'{publicEffect,activeDecisionSecondsRemaining}',coalesce(to_jsonb(response_seconds),
      'null'::jsonb));
  END IF;
  result:=result || jsonb_build_object('stateVersion',version,'isPrivate',private_room, 'stateChangedAt',changed_at,
    'snapshotAt',clock_timestamp());
END
$procedure$;

-- Назначение: Присоединить пользователя к комнате.
-- Как работает: Проверяет код для закрытой комнаты, затем добавляет игрока и при заполнении запускает партию.
CREATE OR REPLACE PROCEDURE game_api.join_game(
  IN p_game_id bigint,
  IN p_actor_user_id bigint,
  IN p_join_code text,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  g game_sessions%ROWTYPE;
BEGIN
  SELECT * INTO g
    FROM game_sessions
    WHERE id=p_game_id FOR UPDATE;
  IF NOT FOUND OR (g.is_private AND (p_join_code IS NULL OR upper(trim(p_join_code)) IS DISTINCT
    FROM trim(g.join_code))) THEN
    RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002';
  END IF;
  CALL game_internal.join_game(p_game_id,p_actor_user_id,result);
END
$procedure$;

-- Назначение: Войти по коду приглашения.
-- Как работает: Находит ожидающую комнату по коду и передаёт вход в процедуру проверки участия.
CREATE OR REPLACE PROCEDURE game_api.join_game_by_code(IN p_join_code text, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  gid bigint;
BEGIN
  SELECT id INTO gid
    FROM game_sessions
    WHERE join_code=upper(trim(p_join_code)) AND status='Waiting';
  IF gid IS NULL THEN
    RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002';
  END IF;
  CALL game_api.join_game(gid,p_actor_user_id,p_join_code,result);
END
$procedure$;

-- Назначение: Вывести игрока из ожидающей комнаты.
-- Как работает: Блокирует партию, удаляет участие и при необходимости передаёт права хоста следующему игроку.
CREATE OR REPLACE PROCEDURE game_api.leave_lobby(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  pid bigint;
  new_host bigint;
  remaining integer;
BEGIN
  PERFORM 1
    FROM game_sessions
    WHERE id=p_game_id AND status='Waiting' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Waiting game not found' USING ERRCODE='P0002';
  END IF;
  SELECT id INTO pid
    FROM player_sessions
    WHERE game_id=p_game_id AND user_id=p_actor_user_id;
  IF pid IS NULL THEN
    RAISE EXCEPTION 'Player not found' USING ERRCODE='P0002';
  END IF;
  DELETE
    FROM player_sessions
    WHERE id=pid;
  SELECT count(*) INTO remaining
    FROM player_sessions
    WHERE game_id=p_game_id;
  IF remaining=0 THEN
    UPDATE game_sessions
      SET status='Cancelled',player_count=0,finished_at=CURRENT_TIMESTAMP
      WHERE id=p_game_id;
  ELSE
    SELECT user_id INTO new_host
      FROM player_sessions
      WHERE game_id=p_game_id
      ORDER BY seat_position
      LIMIT 1;
    UPDATE game_sessions
      SET player_count=remaining,host_user_id=CASE WHEN host_user_id=p_actor_user_id THEN new_host ELSE host_user_id END
      WHERE id=p_game_id;
  END IF;
  result:=jsonb_build_object('gameId',p_game_id,'left',true,'status',CASE WHEN remaining=0 THEN 'cancelled'
    ELSE 'waiting' END,'playerCount',remaining);
END
$procedure$;

-- Назначение: Получить журнал партии.
-- Как работает: Проверяет участие и возвращает страницу публичных событий без закрытых данных рук.
CREATE OR REPLACE PROCEDURE game_api.list_events(
  IN p_game_id bigint,
  IN p_actor_user_id bigint,
  IN p_limit integer,
  IN p_offset integer,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  PERFORM game_internal.require_player(p_game_id,p_actor_user_id);
  SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY event_id DESC),'[]'), 'limit',p_limit,'offset',
    p_offset,'total',(SELECT count(*) FROM game_actions WHERE game_id=p_game_id)) INTO result
    FROM (SELECT ga.id event_id,jsonb_build_object('id',ga.id,'type',ga.type,'playerId',ga.player_id, 'createdAt',
      ga.created_at,'payload',jsonb_strip_nulls(jsonb_build_object('count',ga.payload->'count', 'fromPlayerId',
      ga.payload->'fromPlayerId','toPlayerId',ga.payload->'toPlayerId', 'sourcePlayerId',ga.payload->'sourcePlayerId',
      'targetPlayerId',ga.payload->'targetPlayerId', 'effectCode',ga.payload->'effectCode','reason',
      ga.payload->'reason'))) item FROM game_actions ga WHERE ga.game_id=p_game_id
      ORDER BY ga.id DESC LIMIT p_limit OFFSET p_offset) q;
END
$procedure$;

-- Назначение: Показать список доступных комнат.
-- Как работает: Фильтрует открытые партии по статусу, применяет limit/offset и возвращает сведения о комнатах.
CREATE OR REPLACE PROCEDURE game_api.list_games(IN p_status text, IN p_limit integer, IN p_offset integer, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  IF p_limit NOT BETWEEN 1 AND 100 OR p_offset<0 OR lower(p_status) NOT IN ('waiting','active','finished') THEN
    RAISE EXCEPTION 'Invalid list parameters' USING ERRCODE='22023';
  END IF;
  SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY created_at DESC),'[]'::jsonb), 'limit',p_limit,
    'offset',p_offset,'total',(SELECT count(*) FROM game_sessions WHERE lower(status)=lower(p_status)
    AND NOT is_private)) INTO result
    FROM (SELECT gs.created_at,jsonb_build_object('gameId',gs.id,'joinCode',gs.join_code, 'status',lower(gs.status),
      'hostUserId',gs.host_user_id,'hostName',u.name,'playerCount',gs.player_count, 'maxPlayers',gs.max_players,'createdAt',
      gs.created_at,'isPrivate',false) item FROM game_sessions gs JOIN users u ON u.id=gs.host_user_id
      WHERE lower(gs.status)=lower(p_status) AND NOT gs.is_private
      ORDER BY gs.created_at DESC LIMIT p_limit OFFSET p_offset) q;
END
$procedure$;

-- Назначение: Показать партии пользователя.
-- Как работает: Отбирает партии по участию и статусу, применяет пагинацию и возвращает JSON.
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
  IF lower(p_status) NOT IN ('waiting','active','finished') OR p_limit NOT BETWEEN 1 AND 100 OR p_offset<0 THEN
    RAISE EXCEPTION 'Invalid list parameters' USING ERRCODE='22023';
  END IF;
  SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY sort_at DESC),'[]'::jsonb), 'limit',p_limit,'offset',
    p_offset,'total',(SELECT count(*) FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id
    WHERE ps.user_id=p_actor_user_id AND ps.is_active AND lower(gs.status)=lower(p_status))) INTO result
    FROM (SELECT coalesce(gs.finished_at,gs.started_at,gs.created_at) sort_at, jsonb_build_object('gameId',gs.id,'status',
      lower(gs.status),'joinCode',gs.join_code, 'hostName',(SELECT name FROM users WHERE id=gs.host_user_id),'hostUserId',
      gs.host_user_id, 'playerCount',gs.player_count,'maxPlayers',gs.max_players,'isPrivate',gs.is_private, 'createdAt',
      gs.created_at,'startedAt',gs.started_at,'finishedAt',gs.finished_at, 'myRole',lower(ps.role),'winnerTeam',
      gr.winner_team) item FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id LEFT
      JOIN game_results gr ON gr.game_id=gs.id WHERE ps.user_id=p_actor_user_id AND ps.is_active
      AND lower(gs.status)=lower(p_status) ORDER BY sort_at DESC LIMIT p_limit OFFSET p_offset) q;
END
$procedure$;

-- Назначение: Разыграть карту действия.
-- Как работает: Проверяет карту и параметры конкретного эффекта, создаёт ожидающий эффект и направляет его в обработчик карты.
CREATE OR REPLACE PROCEDURE game_api.play_action_card(
  IN p_game_id bigint,
  IN p_actor_user_id bigint,
  IN p_card_instance_id bigint,
  IN p_target_player_id bigint,
  IN p_target_zone text,
  IN p_target_card_instance_id bigint,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  actor bigint;
  tid bigint;
  eid bigint;
  code text;
BEGIN
  PERFORM 1
    FROM game_sessions
    WHERE id=p_game_id AND status='Active' FOR UPDATE;
  actor:=game_internal.require_player(p_game_id,p_actor_user_id);
  tid:=game_internal.current_turn_id(p_game_id);
  IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase='Play' AND deadline_at>CURRENT_TIMESTAMP) THEN
    RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001';
  END IF;
  SELECT c.effect_code INTO code
    FROM card_instances ci
    JOIN cards c ON c.id=ci.card_id
    WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand'
      AND c.type='Action' AND c.effect_code<>'parry';
  IF code IS NULL THEN
    RAISE EXCEPTION 'Action card not owned' USING ERRCODE='22023';
  END IF;
  IF code IN('rest','trick') AND (p_target_player_id IS NULL OR p_target_player_id=actor OR p_target_zone IS NOT NULL
    OR p_target_card_instance_id IS NOT NULL) OR code='geisha' AND (p_target_player_id IS NULL OR p_target_player_id=actor
    OR p_target_zone IS NULL OR p_target_zone NOT IN('hand','table') OR (p_target_zone='hand'
    AND p_target_card_instance_id IS NOT NULL) OR (p_target_zone='table' AND p_target_card_instance_id IS NULL))
    OR code NOT IN('rest','trick','geisha') AND (p_target_player_id IS NOT NULL OR p_target_zone IS NOT NULL
    OR p_target_card_instance_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Invalid parameters for action card' USING ERRCODE='22023';
  END IF;
  IF p_target_player_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM player_sessions WHERE id=p_target_player_id
    AND game_id=p_game_id AND is_active) THEN
    RAISE EXCEPTION 'Target is not in game' USING ERRCODE='22023';
  END IF;
  IF code IN('trick','geisha') AND p_target_zone IS DISTINCT FROM 'table' AND NOT EXISTS(SELECT 1 FROM card_instances
    WHERE game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Hand') THEN
    RAISE EXCEPTION 'Target has no hand cards' USING ERRCODE='22023';
  END IF;
  UPDATE card_instances
    SET location='Resolving'
    WHERE id=p_card_instance_id;
  INSERT INTO pending_effects(game_id,source_player_id,card_instance_id,effect_code,payload,status,created_at)
    VALUES(p_game_id,actor,p_card_instance_id,code,jsonb_build_object('targetPlayerId',p_target_player_id,'targetZone',
      p_target_zone,'targetCardInstanceId',p_target_card_instance_id),'Pending',CURRENT_TIMESTAMP)
    RETURNING id INTO eid;
  CALL game_internal.dispatch_action_effect(p_game_id,eid,actor,p_card_instance_id,p_target_player_id,p_target_zone,
    p_target_card_instance_id);
  IF NOT EXISTS(SELECT 1 FROM pending_decisions WHERE effect_id=eid) THEN
    CALL game_internal.close_pending_effect(p_game_id,eid);
  END IF;
  result:=jsonb_build_object('gameId',p_game_id,'actionId',eid,'effectId',eid,'effectCode',code,'pendingDecisionIds',
    coalesce((SELECT jsonb_agg(id ORDER BY queue_position) FROM pending_decisions WHERE effect_id=eid),'[]'::jsonb),
    'affectedPlayerIds',CASE WHEN code IN('battle_cry','jujutsu','tea_ceremony') THEN coalesce((SELECT jsonb_agg(id
    ORDER BY seat_position) FROM player_sessions WHERE game_id=p_game_id AND is_active AND id<>actor),'[]'::jsonb)
    WHEN p_target_player_id IS NOT NULL THEN jsonb_build_array(p_target_player_id) ELSE '[]'::jsonb END,'gameStatus',(
    SELECT lower(status) FROM game_sessions WHERE id=p_game_id),'status',CASE WHEN EXISTS(SELECT 1 FROM pending_decisions
    WHERE effect_id=eid) THEN 'waiting_decision' ELSE 'resolved' END);
END
$procedure$;

-- Назначение: Выложить постоянное свойство.
-- Как работает: Проверяет активный ход и карту в руке, отклоняет повтор свойства и переносит карту на стол.
CREATE OR REPLACE PROCEDURE game_api.play_property(
  IN p_game_id bigint,
  IN p_actor_user_id bigint,
  IN p_card_instance_id bigint,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  actor bigint;
  code text;
BEGIN
  PERFORM 1
    FROM game_sessions
    WHERE id=p_game_id AND status='Active' FOR UPDATE;
  actor:=game_internal.require_player(p_game_id,p_actor_user_id);
  IF NOT EXISTS(SELECT 1 FROM turns WHERE id=game_internal.current_turn_id(p_game_id) AND player_id=actor AND phase='Play'
    AND deadline_at>CURRENT_TIMESTAMP) THEN
    RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001';
  END IF;
  SELECT c.effect_code INTO code
    FROM card_instances ci
    JOIN cards c ON c.id=ci.card_id
    WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand'
      AND c.type='Property';
  IF code IS NULL THEN
    RAISE EXCEPTION 'Property card not owned' USING ERRCODE='22023';
  END IF;
  CALL game_internal.apply_property_effect(p_game_id,actor,p_card_instance_id,code);
  CALL game_internal.reset_action_deadline(p_game_id);
  result:=jsonb_build_object('gameId',p_game_id,'cardInstanceId',p_card_instance_id,'propertyCode',code, 'copiesInPlay',(
    SELECT count(*) FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.game_id=p_game_id
    AND ci.holder_player_id=actor AND ci.location='Table' AND c.effect_code=code),'gameStatus','active');
END
$procedure$;

-- Назначение: Разыграть карту оружия по цели.
-- Как работает: Блокирует партию, проверяет ход, карту, лимит оружия и допустимую цель; создаёт эффект атаки и реакцию защитника.
CREATE OR REPLACE PROCEDURE game_api.play_weapon(
  IN p_game_id bigint,
  IN p_actor_user_id bigint,
  IN p_card_instance_id bigint,
  IN p_target_player_id bigint,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  actor bigint;
  tid bigint;
  eid bigint;
  turnrow turns%ROWTYPE;
  weapon_limit integer;
  active_count integer;
  actor_rank integer;
  target_rank integer;
  attack_distance integer;
  armor_bonus integer;
  max_range integer;
  ignores_distance boolean;
BEGIN
  PERFORM 1
    FROM game_sessions
    WHERE id=p_game_id AND status='Active' FOR UPDATE;
  actor:=game_internal.require_player(p_game_id,p_actor_user_id);
  tid:=game_internal.current_turn_id(p_game_id);
  SELECT * INTO turnrow
    FROM turns
    WHERE id=tid;
  IF turnrow.player_id<>actor OR turnrow.phase<>'Play' OR turnrow.deadline_at<=CURRENT_TIMESTAMP THEN
    RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001';
  END IF;
  SELECT 1+count(*)::integer INTO weapon_limit
    FROM card_instances ci
    JOIN cards c ON c.id=ci.card_id
    WHERE ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Table' AND c.effect_code='focus';
  IF turnrow.weapons_played>=weapon_limit THEN
    RAISE EXCEPTION 'Weapon limit reached' USING ERRCODE='P0001';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id
    AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand' AND c.type='Weapon') THEN
    RAISE EXCEPTION 'Weapon card not owned' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM player_sessions ps WHERE ps.id=p_target_player_id AND ps.game_id=p_game_id AND ps.is_active
    AND ps.resilience_current>0 AND EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=ps.id AND location='Hand'))
    OR p_target_player_id=actor THEN
    RAISE EXCEPTION 'Invalid target' USING ERRCODE='22023';
  END IF;
  WITH ranked AS (SELECT id,row_number() OVER(ORDER BY seat_position)::integer rn,count(*) OVER()::integer cnt
    FROM player_sessions ps WHERE game_id=p_game_id AND is_active AND resilience_current>0 AND EXISTS(SELECT 1
    FROM card_instances WHERE holder_player_id=ps.id AND location='Hand')) SELECT max(cnt),max(rn) FILTER(WHERE id=actor),
    max(rn) FILTER(WHERE id=p_target_player_id) INTO active_count,actor_rank,target_rank
    FROM ranked;
  attack_distance:=least(abs(actor_rank-target_rank),active_count-abs(actor_rank-target_rank));
  SELECT count(*)::integer + CASE WHEN EXISTS(SELECT 1 FROM player_sessions ps JOIN characters ch ON ch.id=ps.character_id
    WHERE ps.id=p_target_player_id AND ch.ability_code='benkei') THEN 1 ELSE 0 END INTO armor_bonus
    FROM card_instances ci
    JOIN cards c ON c.id=ci.card_id
    WHERE ci.game_id=p_game_id AND ci.holder_player_id=p_target_player_id AND ci.location='Table' AND c.effect_code='armor';
  SELECT cw.attack_difficulty INTO max_range
    FROM card_instances ci
    JOIN card_weapons cw ON cw.card_id=ci.card_id
    WHERE ci.id=p_card_instance_id;
  SELECT EXISTS(SELECT 1 FROM player_sessions ps JOIN characters ch ON ch.id=ps.character_id WHERE ps.id=actor
    AND ch.ability_code='kojiro') INTO ignores_distance;
  IF NOT ignores_distance AND attack_distance+armor_bonus>max_range THEN
    RAISE EXCEPTION 'Target is out of weapon range' USING ERRCODE='22023';
  END IF;
  UPDATE card_instances
    SET location='Resolving'
    WHERE id=p_card_instance_id;
  UPDATE turns
    SET weapons_played=weapons_played+1
    WHERE id=tid;
  INSERT INTO pending_effects(game_id,source_player_id,card_instance_id,effect_code,payload,status,created_at)
    SELECT p_game_id,actor,p_card_instance_id,c.effect_code,jsonb_build_object('targetPlayerId',p_target_player_id),
    'Pending',CURRENT_TIMESTAMP
    FROM card_instances ci
    JOIN cards c ON c.id=ci.card_id
    WHERE ci.id=p_card_instance_id
    RETURNING id INTO eid;
  CALL game_internal.play_weapon_effect(p_game_id,eid,actor,p_target_player_id,p_card_instance_id);
  SELECT jsonb_build_object('gameId',p_game_id,'actionId',eid,'effectId',eid,'decisionId',d.id,'reactionSecondsRemaining',
    greatest(0,ceil(extract(epoch FROM d.deadline_at-CURRENT_TIMESTAMP))::integer),'status','waiting_reaction') INTO result
    FROM pending_decisions d
    WHERE d.effect_id=eid AND d.status='Active'
    LIMIT 1;
END
$procedure$;

-- Назначение: Обработать просроченные действия фоновым процессом.
-- Как работает: Выбирает истёкшие решения и ходы с блокировкой SKIP LOCKED и запускает их автоматическое завершение.
CREATE OR REPLACE PROCEDURE game_api.process_timeouts(IN p_batch_limit integer, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  d record;
  t record;
  decisions integer:=0;
  turns_count integer:=0;
  now_at timestamptz:=CURRENT_TIMESTAMP;
BEGIN
  IF p_batch_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'Invalid batch limit' USING ERRCODE='22023';
  END IF;
  FOR d IN SELECT pd.id,pd.game_id FROM pending_decisions pd JOIN game_sessions gs ON gs.id=pd.game_id
    AND gs.status='Active' WHERE pd.status='Active' AND pd.deadline_at<=now_at
    ORDER BY pd.deadline_at LIMIT p_batch_limit FOR UPDATE OF pd SKIP LOCKED LOOP
    CALL game_internal.expire_decision(d.game_id,d.id,now_at);
    decisions:=decisions+1;
  END LOOP;
  FOR t IN SELECT tr.id,tr.game_id FROM turns tr JOIN game_sessions gs ON gs.id=tr.game_id AND gs.status='Active'
    WHERE tr.ended_at IS NULL AND tr.phase IN ('Play','Discard') AND tr.deadline_at<=now_at
    ORDER BY tr.deadline_at LIMIT greatest(0,p_batch_limit-decisions) FOR UPDATE OF tr SKIP LOCKED LOOP
    CALL game_internal.process_expired_turn(t.game_id,t.id,now_at);
    turns_count:=turns_count+1;
  END LOOP;
  result:=jsonb_build_object('processedDecisions',decisions,'processedTurns',turns_count,'processedAt',now_at);
END
$procedure$;

-- Назначение: Ответить на ожидающее решение.
-- Как работает: Проверяет владельца и срок активного решения, применяет выбор через внутренний обработчик и проверяет конец партии.
CREATE OR REPLACE PROCEDURE game_api.resolve_decision(
  IN p_game_id bigint,
  IN p_actor_user_id bigint,
  IN p_decision_id bigint,
  IN p_choice text,
  IN p_card_instance_id bigint,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  actor bigint;
  effect bigint;
BEGIN
  PERFORM 1
    FROM game_sessions
    WHERE id=p_game_id AND status='Active' FOR UPDATE;
  actor:=game_internal.require_player(p_game_id,p_actor_user_id);
  SELECT effect_id INTO effect
    FROM pending_decisions
    WHERE id=p_decision_id AND game_id=p_game_id AND player_id=actor AND status='Active' AND deadline_at>CURRENT_TIMESTAMP;
  IF effect IS NULL THEN
    RAISE EXCEPTION 'Decision unavailable' USING ERRCODE='P0002';
  END IF;
  CALL game_internal.resolve_decision_effect(p_game_id,p_decision_id,p_choice,p_card_instance_id);
  CALL game_internal.check_game_finished(p_game_id,actor,'honor_depleted');
  result:=jsonb_build_object('gameId',p_game_id,'decisionId',p_decision_id,'choice',p_choice,'resolved',true,
    'nextDecisionId',(SELECT id FROM pending_decisions WHERE effect_id=effect AND status='Active'
    ORDER BY queue_position LIMIT 1),'gameStatus',(SELECT lower(status) FROM game_sessions WHERE id=p_game_id));
END
$procedure$;

-- Назначение: Запустить партию по команде хоста.
-- Как работает: Проверяет хоста и число игроков, затем вызывает инициализацию ролей, персонажей, колоды и первого хода.
CREATE OR REPLACE PROCEDURE game_api.start_game(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  CALL game_internal.validate_game_start(p_game_id,p_actor_user_id);
  CALL game_internal.initialize_game(p_game_id);
  result:=jsonb_build_object('gameId',p_game_id,'status','active','startedAt',CURRENT_TIMESTAMP);
END
$procedure$;

-- ===== game_internal =====

-- Назначение: Активировать следующее решение.
-- Как работает: Находит первое ожидающее решение эффекта, открывает его и задаёт собственный таймер ответа.
CREATE OR REPLACE PROCEDURE game_internal.activate_next_decision(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  activated integer;
BEGIN
  UPDATE pending_decisions d
    SET status='Active', deadline_at=CURRENT_TIMESTAMP+make_interval(secs=>gs.reaction_duration_seconds)
    FROM game_sessions gs
    WHERE d.id=(SELECT id FROM pending_decisions WHERE game_id=p_game_id AND effect_id=p_effect_id AND status='Pending'
      ORDER BY queue_position LIMIT 1) AND gs.id=p_game_id;
  GET DIAGNOSTICS activated = ROW_COUNT;
  IF activated>0 THEN
    UPDATE turns
      SET phase='WaitingReaction'
      WHERE id=game_internal.current_turn_id(p_game_id);
  END IF;
END
$procedure$;

-- Назначение: Применить эффект после успешного удара.
-- Как работает: Если атакующий играет за Томоэ, добирает ему одну карту.
CREATE OR REPLACE PROCEDURE game_internal.apply_after_weapon_hit(
  IN p_game_id bigint,
  IN p_attacker_player_id bigint,
  IN p_target_player_id bigint,
  IN p_effect_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  IF EXISTS(SELECT 1 FROM player_sessions ps JOIN characters c ON c.id=ps.character_id WHERE ps.id=p_attacker_player_id
    AND c.ability_code='tomoe') THEN
    CALL game_internal.draw_cards(p_game_id,p_attacker_player_id,1,'tomoe');
  END IF;
END
$procedure$;

-- Назначение: Применить Боевой клич.
-- Как работает: Создаёт последовательные решения других игроков: защититься картой либо принять рану.
CREATE OR REPLACE PROCEDURE game_internal.apply_battle_cry(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_source_player_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  p record;
  q integer:=1;
  secs integer;
BEGIN
  SELECT reaction_duration_seconds INTO secs
    FROM game_sessions
    WHERE id=p_game_id;
  FOR p IN SELECT id FROM player_sessions ps WHERE game_id=p_game_id AND is_active AND id<>p_source_player_id
    AND resilience_current>0 AND EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=ps.id AND location='Hand')
    ORDER BY seat_position LOOP
    CALL game_internal.enqueue_decision(p_game_id,p_effect_id,p.id,'battle_cry','["parry","accept"]','accept',
      CURRENT_TIMESTAMP+make_interval(secs=>secs),q,'{}');
    q:=q+1;
  END LOOP;
  CALL game_internal.activate_next_decision(p_game_id,p_effect_id);
  UPDATE pending_effects
    SET status='Active'
    WHERE id=p_effect_id;
END
$procedure$;

-- Назначение: Снять честь при исчерпании колоды.
-- Как работает: Уменьшает число жетонов чести у активных игроков на один, не опуская значение ниже нуля.
CREATE OR REPLACE PROCEDURE game_internal.apply_deck_exhaustion_penalty(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE player_sessions
    SET honor_tokens=greatest(0,honor_tokens-1)
    WHERE game_id=p_game_id AND is_active;
END
$procedure$;

-- Назначение: Применить Гейшу.
-- Как работает: Сбрасывает случайную карту руки цели либо указанное открытое свойство со стола.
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

-- Назначение: Применить Дзюдзюцу.
-- Как работает: Создаёт решения других игроков: сбросить оружие либо получить рану.
CREATE OR REPLACE PROCEDURE game_internal.apply_jujutsu(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_source_player_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  p record;
  q integer:=1;
  secs integer;
BEGIN
  SELECT reaction_duration_seconds INTO secs
    FROM game_sessions
    WHERE id=p_game_id;
  FOR p IN SELECT id FROM player_sessions ps WHERE game_id=p_game_id AND is_active AND id<>p_source_player_id
    AND resilience_current>0 AND EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=ps.id AND location='Hand')
    ORDER BY seat_position LOOP
    CALL game_internal.enqueue_decision(p_game_id,p_effect_id,p.id,'jujutsu','["discard_weapon","accept"]','accept',
      CURRENT_TIMESTAMP+make_interval(secs=>secs),q,'{}');
    q:=q+1;
  END LOOP;
  CALL game_internal.activate_next_decision(p_game_id,p_effect_id);
  UPDATE pending_effects
    SET status='Active'
    WHERE id=p_effect_id;
END
$procedure$;

-- Назначение: Применить постоянное свойство.
-- Как работает: Перемещает синюю карту из руки на стол игрока и фиксирует розыгрыш.
CREATE OR REPLACE PROCEDURE game_internal.apply_property_effect(
  IN p_game_id bigint,
  IN p_player_id bigint,
  IN p_card_instance_id bigint,
  IN p_effect_code text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE card_instances
    SET location='Table',holder_player_id=p_player_id,position=NULL
    WHERE id=p_card_instance_id AND game_id=p_game_id;
END
$procedure$;

-- Назначение: Применить Отдых.
-- Как работает: Восстанавливает стойкость владельца и даёт карту выбранному игроку.
CREATE OR REPLACE PROCEDURE game_internal.apply_rest(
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
  UPDATE player_sessions ps
    SET resilience_current=c.base_resilience
    FROM characters c
    WHERE ps.id=p_source_player_id AND ps.character_id=c.id;
  CALL game_internal.draw_cards(p_game_id,p_target_player_id,1,'rest');
END
$procedure$;

-- Назначение: Применить Чайную церемонию.
-- Как работает: Даёт владельцу три карты и раздаёт остальным участникам по одной.
CREATE OR REPLACE PROCEDURE game_internal.apply_tea_ceremony(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_source_player_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  p record;
BEGIN
  CALL game_internal.draw_cards(p_game_id,p_source_player_id,3,'tea_ceremony');
  FOR p IN SELECT id FROM player_sessions WHERE game_id=p_game_id AND is_active AND id<>p_source_player_id LOOP
    CALL game_internal.draw_cards(p_game_id,p.id,1,'tea_ceremony');
  END LOOP;
END
$procedure$;

-- Назначение: Применить Хитрость.
-- Как работает: Случайным образом выбирает карту из руки цели и перемещает её владельцу эффекта.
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

-- Назначение: Применить непринятый защитой удар.
-- Как работает: Читает урон карты, учитывает свойства и способности персонажей, наносит раны и запускает эффекты после попадания.
CREATE OR REPLACE PROCEDURE game_internal.apply_weapon_hit(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  e pending_effects%ROWTYPE;
  target_id bigint;
  wounds integer;
  bonus integer;
  is_gintiyo boolean;
BEGIN
  SELECT * INTO e
    FROM pending_effects
    WHERE id=p_effect_id AND game_id=p_game_id;
  target_id:=(e.payload->>'targetPlayerId')::bigint;
  SELECT cw.wounds INTO wounds
    FROM card_instances ci
    JOIN card_weapons cw ON cw.card_id=ci.card_id
    WHERE ci.id=e.card_instance_id;
  SELECT count(*)::integer + CASE WHEN EXISTS(SELECT 1 FROM player_sessions ps JOIN characters c ON c.id=ps.character_id
    WHERE ps.id=e.source_player_id AND c.ability_code='musashi') THEN 1 ELSE 0 END INTO bonus
    FROM card_instances ci
    JOIN cards c ON c.id=ci.card_id
    WHERE ci.game_id=p_game_id AND ci.holder_player_id=e.source_player_id AND ci.location='Table'
      AND c.effect_code='fast_draw';
  SELECT EXISTS(SELECT 1 FROM player_sessions ps JOIN characters c ON c.id=ps.character_id WHERE ps.id=target_id
    AND c.ability_code='gintiyo') INTO is_gintiyo;
  wounds:=coalesce(wounds,1)+bonus;
  IF is_gintiyo THEN
    wounds:=greatest(1,wounds-1);
  END IF;
  CALL game_internal.apply_wounds(p_game_id,e.source_player_id,target_id,wounds,'weapon');
  CALL game_internal.apply_after_weapon_hit(p_game_id,e.source_player_id,target_id,p_effect_id);
END
$procedure$;

-- Назначение: Нанести раны цели.
-- Как работает: Уменьшает стойкость, пишет событие; при нуле сбрасывает руку, передаёт честь и проверяет конец партии.
CREATE OR REPLACE PROCEDURE game_internal.apply_wounds(
  IN p_game_id bigint,
  IN p_source_player_id bigint,
  IN p_target_player_id bigint,
  IN p_wound_count integer,
  IN p_source_code text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  became_harmless boolean;
BEGIN
  IF p_wound_count<0 THEN
    RAISE EXCEPTION 'Invalid wound count' USING ERRCODE='22023';
  END IF;
  UPDATE player_sessions
    SET resilience_current=greatest(0,resilience_current-p_wound_count)
    WHERE id=p_target_player_id AND game_id=p_game_id;
  SELECT resilience_current=0 INTO became_harmless
    FROM player_sessions
    WHERE id=p_target_player_id;
  INSERT INTO game_actions(game_id,player_id,type,payload)
    VALUES(p_game_id,p_target_player_id,'wounds',jsonb_build_object('sourcePlayerId',p_source_player_id,'count',
      p_wound_count,'source',p_source_code));
  IF became_harmless THEN
    CALL game_internal.make_harmless(p_game_id,p_target_player_id,p_source_player_id,'zero_resilience');
    IF p_source_player_id IS NOT NULL THEN
      CALL game_internal.transfer_honor(p_game_id,p_target_player_id,p_source_player_id,1,'defeated');
    END IF;
    CALL game_internal.check_game_finished(p_game_id,p_target_player_id,'honor_depleted');
  END IF;
END
$procedure$;

-- Назначение: Случайно назначить персонажей.
-- Как работает: Перемешивает игроков и персонажей, записывает персонажа и начальную стойкость каждому игроку.
CREATE OR REPLACE PROCEDURE game_internal.assign_characters(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  WITH players AS (SELECT id,row_number() OVER(ORDER BY random()) rn FROM player_sessions WHERE game_id=p_game_id
    AND is_active), chars AS (SELECT id,base_resilience,row_number() OVER(ORDER BY random()) rn FROM characters),
    char_count AS (SELECT count(*) n FROM chars) UPDATE player_sessions ps
    SET character_id=c.id,resilience_current=c.base_resilience
    FROM players p CROSS
    JOIN char_count cc
    JOIN chars c ON c.rn=mod(p.rn-1,cc.n)+1
    WHERE ps.id=p.id;
END
$procedure$;

-- Назначение: Случайно назначить роли игрокам.
-- Как работает: Составляет набор ролей по числу игроков, перемешивает места, выдаёт роли и стартовую честь; открывает Сёгуна.
CREATE OR REPLACE PROCEDURE game_internal.assign_roles(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  v_count integer;
  v_roles text[];
  v_player record;
  v_i integer:=1;
BEGIN
  SELECT count(*) INTO v_count
    FROM player_sessions
    WHERE game_id=p_game_id AND is_active;
  v_roles := CASE v_count WHEN 4 THEN ARRAY['Shogun','Samurai','Ninja','Ninja'] WHEN 5 THEN ARRAY['Shogun','Samurai',
    'Ninja','Ninja','Ronin'] WHEN 6 THEN ARRAY['Shogun','Samurai','Ninja','Ninja','Ninja','Ronin'] WHEN 7
    THEN ARRAY['Shogun','Samurai','Samurai','Ninja','Ninja','Ninja','Ronin'] END;
  IF v_roles IS NULL THEN
    RAISE EXCEPTION 'Unsupported player count' USING ERRCODE='22023';
  END IF;
  FOR v_player IN SELECT id FROM player_sessions WHERE game_id=p_game_id AND is_active ORDER BY random() LOOP
    UPDATE player_sessions
      SET role=v_roles[v_i], role_variant=CASE WHEN v_roles[v_i]='Ninja' AND v_count=4 AND v_i=3 THEN 'large_star'
        WHEN v_roles[v_i]='Ninja' AND v_count=4 THEN 'small_star' ELSE 'standard' END, honor_tokens=CASE
        WHEN v_roles[v_i]='Shogun' THEN 5 WHEN v_count=4 THEN 3 ELSE 4 END, is_revealed=(v_roles[v_i]='Shogun')
      WHERE id=v_player.id;
    v_i:=v_i+1;
  END LOOP;
END
$procedure$;

-- Назначение: Автоматически сбросить лишние карты.
-- Как работает: Случайно выбирает требуемое число карт руки и переносит их в сброс.
CREATE OR REPLACE PROCEDURE game_internal.auto_discard_excess(
  IN p_game_id bigint,
  IN p_player_id bigint,
  IN p_required_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  WITH picked AS (SELECT id FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_player_id
    AND location='Hand' ORDER BY random() LIMIT greatest(0,p_required_count)) UPDATE card_instances
    SET location='Discard',holder_player_id=NULL
    WHERE id IN(SELECT id FROM picked);
END
$procedure$;

-- Назначение: Начать ход указанного игрока.
-- Как работает: Создаёт запись хода, восстанавливает стойкость при необходимости, запускает добор и устанавливает время действия.
CREATE OR REPLACE PROCEDURE game_internal.begin_turn(IN p_game_id bigint, IN p_player_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  v_turn_id bigint;
  v_duration integer;
  v_no integer;
BEGIN
  SELECT turn_duration_seconds INTO v_duration
    FROM game_sessions
    WHERE id=p_game_id AND status='Active' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active game not found' USING ERRCODE='P0002';
  END IF;
  SELECT coalesce(max(turn_number),0)+1 INTO v_no
    FROM turns
    WHERE game_id=p_game_id;
  INSERT INTO turns(game_id,player_id,turn_number,phase,deadline_at,created_at,weapons_played,end_requested)
    VALUES(p_game_id,p_player_id,v_no,'Draw',CURRENT_TIMESTAMP+make_interval(secs=>v_duration),CURRENT_TIMESTAMP,0,false)
    RETURNING id INTO v_turn_id;
  UPDATE player_sessions ps
    SET resilience_current=c.base_resilience
    FROM characters c
    WHERE ps.id=p_player_id AND ps.character_id=c.id AND ps.resilience_current=0;
  CALL game_internal.run_draw_phase(p_game_id,v_turn_id,p_player_id);
END
$procedure$;

-- Назначение: Собрать колоду партии.
-- Как работает: Создаёт экземпляры карт по copy_count и присваивает им случайные позиции в колоде.
CREATE OR REPLACE PROCEDURE game_internal.build_deck(IN p_game_id bigint, IN p_ruleset_code text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  DELETE
    FROM card_instances
    WHERE game_id=p_game_id;
  INSERT INTO card_instances(game_id,card_id,location,position) SELECT p_game_id,c.id,'Deck',row_number() OVER(
    ORDER BY random())::integer
    FROM cards c CROSS
    JOIN LATERAL generate_series(1,c.copy_count);
END
$procedure$;

-- Назначение: Рассчитать окончательный результат.
-- Как работает: Применяет штраф к переданной команде и определяет победителя с учётом правил ничьей.
CREATE OR REPLACE FUNCTION game_internal.build_final_scores(p_game_id bigint, p_penalty_team text)
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
WITH base AS (SELECT game_internal.build_scores(p_game_id) data), teams AS ( SELECT item->>'team' team,
  (item->>'score')::integer - CASE WHEN item->>'team'=p_penalty_team THEN 3 ELSE 0 END score FROM base CROSS
  JOIN LATERAL jsonb_array_elements(data->'teamScores') item ), winner AS ( SELECT team FROM teams ORDER BY score DESC,
  CASE team WHEN 'ninja' THEN 0 WHEN 'shogun' THEN 1 ELSE 2 END LIMIT 1 ) SELECT data || jsonb_build_object( 'winnerTeam',(
  SELECT team FROM winner), 'teamScores',(SELECT coalesce(jsonb_agg(jsonb_build_object('team',team,'score',score)
  ORDER BY score DESC),'[]') FROM teams) )
  FROM base
$function$;

-- Назначение: Посчитать очки без штрафа.
-- Как работает: Строит JSON со счётом игроков и команд с учётом множителей.
CREATE OR REPLACE FUNCTION game_internal.build_scores(p_game_id bigint)
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
WITH meta AS ( SELECT count(*)::integer n FROM player_sessions WHERE game_id=p_game_id AND is_active ), players AS (
  SELECT ps.id player_id,ps.user_id,u.name,ps.role,ps.honor_tokens, CASE WHEN ps.role IN ('Shogun','Samurai') THEN 'shogun'
  WHEN ps.role='Ninja' THEN 'ninja' ELSE 'ronin' END team, CASE ps.role WHEN 'Shogun' THEN 1 WHEN 'Samurai' THEN CASE
  WHEN m.n IN (4,6) THEN 2 ELSE 1 END WHEN 'Ninja' THEN CASE WHEN m.n=4 AND ps.role_variant='large_star' THEN 2 ELSE 1 END
  WHEN 'Ronin' THEN CASE WHEN m.n=5 THEN 2 ELSE 3 END ELSE 1 END multiplier FROM player_sessions ps
  JOIN users u ON u.id=ps.user_id CROSS JOIN meta m WHERE ps.game_id=p_game_id AND ps.is_active ), scored AS ( SELECT *,
  honor_tokens*multiplier score FROM players ), teams AS ( SELECT team,sum(score)::integer score FROM scored GROUP BY team ),
  winner AS ( SELECT team FROM teams ORDER BY score DESC,CASE team WHEN 'ninja' THEN 0 WHEN 'shogun' THEN 1
  ELSE 2 END LIMIT 1 ) SELECT jsonb_build_object( 'winnerTeam',(SELECT team FROM winner), 'teamScores',(
  SELECT coalesce(jsonb_agg(jsonb_build_object('team',team,'score',score) ORDER BY score DESC),'[]') FROM teams), 'players',(
  SELECT coalesce(jsonb_agg(jsonb_build_object('playerId',player_id,'userId',user_id,'name',name, 'role',lower(role),
  'roleMultiplier',multiplier,'honorTokens',honor_tokens,'score',score,'team',team) ORDER BY player_id),'[]') FROM scored) )
$function$;

-- Назначение: Обновить версию партии.
-- Как работает: Триггер увеличивает версию при изменении связанных данных в той же транзакции.
CREATE OR REPLACE FUNCTION game_internal.bump_game_version()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  gid bigint;
BEGIN
  IF TG_OP='UPDATE' AND NEW IS NOT DISTINCT FROM OLD THEN
    RETURN NEW;
  END IF;
  IF TG_OP='DELETE' THEN
    gid:=OLD.game_id;
  ELSE
    gid:=NEW.game_id;
  END IF;
  UPDATE game_sessions
    SET state_version=state_version+1,state_changed_at=clock_timestamp()
    WHERE id=gid;
  IF TG_OP='DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END
$function$;

-- Назначение: Обновить версию комнаты.
-- Как работает: Триггер увеличивает версию при изменении статуса, состава или видимости комнаты.
CREATE OR REPLACE FUNCTION game_internal.bump_session_version()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF (NEW.status,NEW.player_count,NEW.max_players,NEW.host_user_id,NEW.is_private) IS DISTINCT FROM (OLD.status,
    OLD.player_count,OLD.max_players,OLD.host_user_id,OLD.is_private) THEN
    NEW.state_version:=OLD.state_version+1;
    NEW.state_changed_at:=clock_timestamp();
  END IF;
  RETURN NEW;
END
$function$;

-- Назначение: Сохранить итоговый счёт команд.
-- Как работает: Вызывает расчёт очков и записывает итоговые значения для завершения партии.
CREATE OR REPLACE PROCEDURE game_internal.calculate_team_scores(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE game_results
    SET scores_json=game_internal.build_scores(p_game_id)
    WHERE game_id=p_game_id;
END
$procedure$;

-- Назначение: Проверить условие конца партии.
-- Как работает: Ищет потерю последнего жетона чести и при выполнении условия вызывает завершение партии.
CREATE OR REPLACE PROCEDURE game_internal.check_game_finished(
  IN p_game_id bigint,
  IN p_trigger_player_id bigint,
  IN p_reason_code text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  IF EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Active') AND EXISTS(SELECT 1 FROM player_sessions
    WHERE game_id=p_game_id AND honor_tokens=0) THEN
    CALL game_internal.finish_game(p_game_id,p_reason_code,CURRENT_TIMESTAMP);
  END IF;
END
$procedure$;

-- Назначение: Завершить обработку эффекта.
-- Как работает: Помечает эффект разрешённым, переносит его карту в сброс, возвращает фазу хода и обновляет таймер.
CREATE OR REPLACE PROCEDURE game_internal.close_pending_effect(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  v_card_instance_id bigint;
BEGIN
  UPDATE pending_effects
    SET status='Resolved',resolved_at=CURRENT_TIMESTAMP
    WHERE id=p_effect_id AND game_id=p_game_id
    RETURNING card_instance_id INTO v_card_instance_id;
  UPDATE card_instances
    SET location='Discard',holder_player_id=NULL
    WHERE id=v_card_instance_id AND location='Resolving';
  UPDATE turns
    SET phase=CASE WHEN end_requested THEN 'Discard' ELSE 'Play' END
    WHERE id=game_internal.current_turn_id(p_game_id) AND EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id
      AND status='Active');
  CALL game_internal.reset_action_deadline(p_game_id);
END
$procedure$;

-- Назначение: Продолжить очередь решений эффекта.
-- Как работает: После ответа активирует следующее решение либо завершает эффект, когда очередь пуста.
CREATE OR REPLACE PROCEDURE game_internal.continue_effect_queue(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  CALL game_internal.activate_next_decision(p_game_id,p_effect_id);
  IF NOT EXISTS(SELECT 1 FROM pending_decisions WHERE effect_id=p_effect_id AND status IN('Pending','Active')) THEN
    CALL game_internal.close_pending_effect(p_game_id,p_effect_id);
  END IF;
END
$procedure$;

-- Назначение: Создать контекст игрового эффекта.
-- Как работает: Записывает источник, карту, код эффекта и payload в pending_effects.
CREATE OR REPLACE PROCEDURE game_internal.create_pending_effect(
  IN p_game_id bigint,
  IN p_source_player_id bigint,
  IN p_card_instance_id bigint,
  IN p_effect_code text,
  IN p_payload jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  INSERT INTO pending_effects(game_id,source_player_id,card_instance_id,effect_code,payload,status,created_at)
    VALUES(p_game_id,p_source_player_id,p_card_instance_id,p_effect_code,coalesce(p_payload,'{}'), 'Pending',
      CURRENT_TIMESTAMP);
END
$procedure$;

-- Назначение: Запросить реакцию на оружие.
-- Как работает: Создаёт активное решение защитника с вариантами parry/accept и переводит ход в ожидание реакции.
CREATE OR REPLACE PROCEDURE game_internal.create_weapon_reaction(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_target_player_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  secs integer;
BEGIN
  SELECT reaction_duration_seconds INTO secs
    FROM game_sessions
    WHERE id=p_game_id;
  INSERT INTO pending_decisions(game_id,effect_id,player_id,kind,allowed_choices,default_choice,deadline_at,status,payload,
    queue_position)
    VALUES(p_game_id,p_effect_id,p_target_player_id,'weapon_reaction','["parry","accept"]','accept',
      CURRENT_TIMESTAMP+make_interval(secs=>secs),'Active','{}',1);
  UPDATE pending_effects
    SET status='Active'
    WHERE id=p_effect_id;
  UPDATE turns
    SET phase='WaitingReaction'
    WHERE id=game_internal.current_turn_id(p_game_id);
END
$procedure$;

-- Назначение: Найти текущий ход партии.
-- Как работает: Возвращает последний ход, у которого ещё не заполнено ended_at.
CREATE OR REPLACE FUNCTION game_internal.current_turn_id(p_game_id bigint)
RETURNS bigint
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
SELECT id
  FROM turns
  WHERE game_id=p_game_id AND ended_at IS NULL
  ORDER BY turn_number DESC
  LIMIT 1
$function$;

-- Назначение: Раздать начальные руки.
-- Как работает: Идёт от места Сёгуна по кругу и вызывает добор с количеством карт 4/5/5/6/6/7/7.
CREATE OR REPLACE PROCEDURE game_internal.deal_initial_hands(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  p record;
  n integer:=0;
  shogun_seat integer;
  player_total integer;
  hand_sizes integer[]:=ARRAY[4,5,5,6,6,7,7];
BEGIN
  SELECT seat_position INTO shogun_seat
    FROM player_sessions
    WHERE game_id=p_game_id AND role='Shogun';
  SELECT count(*) INTO player_total
    FROM player_sessions
    WHERE game_id=p_game_id AND is_active;
  FOR p IN SELECT id FROM player_sessions WHERE game_id=p_game_id AND is_active
    ORDER BY mod(seat_position-shogun_seat+player_total,player_total) LOOP
    CALL game_internal.draw_cards(p_game_id,p.id,hand_sizes[n+1],'initial_hand');
    n:=n+1;
  END LOOP;
END
$procedure$;

-- Назначение: Сбросить выбранные карты игрока.
-- Как работает: Проверяет принадлежность всех переданных экземпляров руке и переносит их в Discard.
CREATE OR REPLACE PROCEDURE game_internal.discard_selected_cards(
  IN p_game_id bigint,
  IN p_player_id bigint,
  IN p_card_instance_ids bigint[]
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  n integer;
  owned integer;
BEGIN
  n:=coalesce(array_length(p_card_instance_ids,1),0);
  SELECT count(*) INTO owned
    FROM card_instances
    WHERE id=ANY(coalesce(p_card_instance_ids,ARRAY[]::bigint[])) AND game_id=p_game_id AND holder_player_id=p_player_id
      AND location='Hand';
  IF n<>owned THEN
    RAISE EXCEPTION 'Invalid cards to discard' USING ERRCODE='22023';
  END IF;
  UPDATE card_instances
    SET location='Discard',holder_player_id=NULL,position=NULL
    WHERE id=ANY(coalesce(p_card_instance_ids,ARRAY[]::bigint[]));
END
$procedure$;

-- Назначение: Выбрать обработчик карты действия.
-- Как работает: Читает effect_code и вызывает соответствующую процедуру эффекта карты.
CREATE OR REPLACE PROCEDURE game_internal.dispatch_action_effect(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_source_player_id bigint,
  IN p_card_instance_id bigint,
  IN p_target_player_id bigint,
  IN p_target_zone text,
  IN p_target_card_instance_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  code text;
BEGIN
  SELECT c.effect_code INTO code
    FROM card_instances ci
    JOIN cards c ON c.id=ci.card_id
    WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id;
  CASE code WHEN 'battle_cry' THEN CALL game_internal.apply_battle_cry(p_game_id,p_effect_id,p_source_player_id);
  WHEN 'jujutsu' THEN CALL game_internal.apply_jujutsu(p_game_id,p_effect_id,p_source_player_id);
  WHEN 'rest' THEN CALL game_internal.apply_rest(p_game_id,p_effect_id,p_source_player_id,p_target_player_id);
  WHEN 'trick' THEN CALL game_internal.apply_trick(p_game_id,p_effect_id,p_source_player_id,p_target_player_id);
  WHEN 'geisha' THEN CALL game_internal.apply_geisha(p_game_id,p_effect_id,p_source_player_id,p_target_player_id,
    p_target_zone,p_target_card_instance_id);
  WHEN 'tea_ceremony' THEN CALL game_internal.apply_tea_ceremony(p_game_id,p_effect_id,p_source_player_id);
ELSE
  RAISE EXCEPTION 'Unsupported action card' USING ERRCODE='22023';
END CASE;
END
$procedure$;

-- Назначение: Добрать карты в руку игрока.
-- Как работает: При нехватке колоды возвращает сброс и снимает честь, затем переносит верхние карты в руку и пишет событие.
CREATE OR REPLACE PROCEDURE game_internal.draw_cards(
  IN p_game_id bigint,
  IN p_player_id bigint,
  IN p_card_count integer,
  IN p_source_code text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  v_missing integer;
  v_drawn integer;
BEGIN
  IF p_card_count<0 THEN
    RAISE EXCEPTION 'card_count cannot be negative' USING ERRCODE='22023';
  END IF;
  IF EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Finished') THEN
    RETURN;
  END IF;
  SELECT greatest(0,p_card_count-count(*)) INTO v_missing
    FROM card_instances
    WHERE game_id=p_game_id AND location='Deck';
  IF v_missing>0 THEN
    UPDATE card_instances
      SET location='Deck',holder_player_id=NULL
      WHERE game_id=p_game_id AND location='Discard';
    WITH shuffled AS (SELECT id,row_number() OVER(ORDER BY random()) pos FROM card_instances WHERE game_id=p_game_id
      AND location='Deck') UPDATE card_instances ci
      SET position=s.pos
      FROM shuffled s
      WHERE ci.id=s.id;
    UPDATE player_sessions
      SET honor_tokens=greatest(0,honor_tokens-1)
      WHERE game_id=p_game_id AND is_active;
    CALL game_internal.check_game_finished(p_game_id,NULL,'honor_depleted');
    IF EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Finished') THEN
      RETURN;
    END IF;
  END IF;
  WITH picked AS (SELECT id FROM card_instances WHERE game_id=p_game_id AND location='Deck'
    ORDER BY position NULLS LAST LIMIT p_card_count FOR UPDATE) UPDATE card_instances
    SET location='Hand',holder_player_id=p_player_id,position=NULL
    WHERE id IN (SELECT id FROM picked);
  GET DIAGNOSTICS v_drawn = ROW_COUNT;
  IF v_drawn>0 THEN
    INSERT INTO game_actions(game_id,player_id,type,payload)
      VALUES(p_game_id,p_player_id,'draw',jsonb_build_object('count',v_drawn,'source',p_source_code));
  END IF;
END
$procedure$;

-- Назначение: Поставить решение игрока в очередь.
-- Как работает: Сохраняет вид, допустимые ответы, ответ по умолчанию, место в очереди и параметры эффекта.
CREATE OR REPLACE PROCEDURE game_internal.enqueue_decision(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_player_id bigint,
  IN p_kind text,
  IN p_allowed_choices jsonb,
  IN p_default_choice text,
  IN p_deadline_at timestamp with time zone,
  IN p_queue_position integer,
  IN p_payload jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  INSERT INTO pending_decisions(game_id,effect_id,player_id,kind,allowed_choices,default_choice,deadline_at,status,payload,
    queue_position)
    VALUES(p_game_id,p_effect_id,p_player_id,p_kind,p_allowed_choices,p_default_choice,p_deadline_at,'Pending',
      coalesce(p_payload,'{}'),p_queue_position);
END
$procedure$;

-- Назначение: Открыть фазу сброса.
-- Как работает: Меняет phase незавершённого хода на Discard.
CREATE OR REPLACE PROCEDURE game_internal.enter_discard_phase(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE turns
    SET phase='Discard'
    WHERE id=p_turn_id AND game_id=p_game_id AND ended_at IS NULL;
END
$procedure$;

-- Назначение: Открыть фазу розыгрыша карт.
-- Как работает: Меняет phase незавершённого хода на Play.
CREATE OR REPLACE PROCEDURE game_internal.enter_play_phase(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE turns
    SET phase='Play'
    WHERE id=p_turn_id AND game_id=p_game_id AND ended_at IS NULL;
END
$procedure$;

-- Назначение: Завершить просроченное решение.
-- Как работает: Проверяет активность и дедлайн, применяет выбор по умолчанию через общий обработчик.
CREATE OR REPLACE PROCEDURE game_internal.expire_decision(
  IN p_game_id bigint,
  IN p_decision_id bigint,
  IN p_processed_at timestamp with time zone
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  d pending_decisions%ROWTYPE;
BEGIN
  SELECT * INTO d
    FROM pending_decisions
    WHERE id=p_decision_id AND game_id=p_game_id AND status='Active' FOR UPDATE;
  IF FOUND THEN
    CALL game_internal.resolve_decision_effect(p_game_id,p_decision_id,d.default_choice,NULL);
    UPDATE pending_decisions
      SET status='Expired',resolved_at=p_processed_at
      WHERE id=p_decision_id;
  END IF;
END
$procedure$;

-- Назначение: Завершить партию.
-- Как работает: Фиксирует причину и время, раскрывает роли и сохраняет неизменяемый итоговый снимок.
CREATE OR REPLACE PROCEDURE game_internal.finish_game(
  IN p_game_id bigint,
  IN p_reason_code text,
  IN p_finished_at timestamp with time zone
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  CALL game_internal.finish_game(p_game_id,p_reason_code,p_finished_at,NULL);
END
$procedure$;

-- Назначение: Завершить партию.
-- Как работает: Фиксирует причину и время, раскрывает роли и сохраняет неизменяемый итоговый снимок.
CREATE OR REPLACE PROCEDURE game_internal.finish_game(
  IN p_game_id bigint,
  IN p_reason_code text,
  IN p_finished_at timestamp with time zone,
  IN p_penalty_team text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  scores jsonb;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Active') THEN
    RETURN;
  END IF;
  scores:=game_internal.build_final_scores(p_game_id,p_penalty_team);
  INSERT INTO game_results(game_id,reason,winner_team,scores_json,finished_at)
    VALUES(p_game_id,p_reason_code,scores->>'winnerTeam',scores,p_finished_at) ON CONFLICT(game_id) DO NOTHING;
  UPDATE game_sessions
    SET status='Finished',finished_at=p_finished_at
    WHERE id=p_game_id;
  UPDATE player_sessions
    SET is_revealed=true
    WHERE game_id=p_game_id;
  UPDATE pending_effects
    SET status='Cancelled',resolved_at=p_finished_at
    WHERE game_id=p_game_id AND status IN ('Pending','Active');
  UPDATE pending_decisions
    SET status='Cancelled',resolved_at=p_finished_at
    WHERE game_id=p_game_id AND status IN ('Pending','Active');
END
$procedure$;

-- Назначение: Завершить ход и передать очередь.
-- Как работает: Помечает ход завершённым, ищет следующего активного игрока по местам и начинает его ход.
CREATE OR REPLACE PROCEDURE game_internal.finish_turn(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  v_seat smallint;
  v_next bigint;
BEGIN
  UPDATE turns
    SET phase='Finished',ended_at=CURRENT_TIMESTAMP
    WHERE id=p_turn_id AND game_id=p_game_id
    RETURNING (SELECT seat_position FROM player_sessions WHERE id=turns.player_id) INTO v_seat;
  SELECT id INTO v_next
    FROM player_sessions
    WHERE game_id=p_game_id AND is_active
    ORDER BY CASE WHEN seat_position>v_seat THEN 0 ELSE 1 END,seat_position
    LIMIT 1;
  IF EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Active') THEN
    CALL game_internal.begin_turn(p_game_id,v_next);
  END IF;
END
$procedure$;

-- Назначение: Собрать снимок партии.
-- Как работает: Проверяет участие и собирает доступное игроку состояние. Публичная обёртка добавляет версию снимка.
CREATE OR REPLACE PROCEDURE game_internal.get_state_snapshot(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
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

-- Назначение: Подготовить новую партию.
-- Как работает: Назначает роли и персонажей, собирает и раздаёт колоду, меняет статус на Active и начинает ход Сёгуна.
CREATE OR REPLACE PROCEDURE game_internal.initialize_game(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  v_shogun bigint;
  v_rules text;
BEGIN
  SELECT ruleset_code INTO v_rules
    FROM game_sessions
    WHERE id=p_game_id FOR UPDATE;
  CALL game_internal.assign_roles(p_game_id);
  CALL game_internal.assign_characters(p_game_id);
  CALL game_internal.build_deck(p_game_id,v_rules);
  CALL game_internal.shuffle_deck(p_game_id);
  CALL game_internal.deal_initial_hands(p_game_id);
  UPDATE game_sessions
    SET status='Active',started_at=CURRENT_TIMESTAMP
    WHERE id=p_game_id;
  SELECT id INTO v_shogun
    FROM player_sessions
    WHERE game_id=p_game_id AND role='Shogun';
  CALL game_internal.begin_turn(p_game_id,v_shogun);
END
$procedure$;

-- Назначение: Добавить игрока в ожидающую комнату.
-- Как работает: Внутренняя процедура проверяет свободное место и запускает заполненную партию. Проверка кода выполняется в публичной обёртке.
CREATE OR REPLACE PROCEDURE game_internal.join_game(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  g game_sessions%ROWTYPE;
  pid bigint;
  seat smallint;
BEGIN
  SELECT * INTO g
    FROM game_sessions
    WHERE id=p_game_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002';
  END IF;
  IF g.status<>'Waiting' OR g.player_count>=g.max_players THEN
    RAISE EXCEPTION 'Game cannot be joined' USING ERRCODE='P0001';
  END IF;
  IF EXISTS(SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND user_id=p_actor_user_id) THEN
    RAISE EXCEPTION 'Already joined' USING ERRCODE='23505';
  END IF;
  SELECT s INTO seat
    FROM generate_series(1,g.max_players) s
    WHERE NOT EXISTS(SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND seat_position=s)
    ORDER BY s
    LIMIT 1;
  INSERT INTO player_sessions(game_id,user_id,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted,
    is_active,joined_at)
    VALUES(p_game_id,p_actor_user_id,seat,4,0,false,false,true,CURRENT_TIMESTAMP)
    RETURNING id INTO pid;
  UPDATE game_sessions
    SET player_count=player_count+1
    WHERE id=p_game_id
    RETURNING * INTO g;
  IF g.player_count=g.max_players THEN
    CALL game_internal.initialize_game(p_game_id);
  END IF;
  result:=jsonb_build_object('gameId',p_game_id,'playerId',pid,'seatPosition',seat,'status',CASE
    WHEN g.player_count=g.max_players THEN 'active' ELSE 'waiting' END,'playerCount',g.player_count,'autoStarted',
    g.player_count=g.max_players);
END
$procedure$;

-- Назначение: Сделать игрока безвредным.
-- Как работает: Сбрасывает его руку и записывает событие с причиной и источником.
CREATE OR REPLACE PROCEDURE game_internal.make_harmless(
  IN p_game_id bigint,
  IN p_player_id bigint,
  IN p_source_player_id bigint,
  IN p_reason_code text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE card_instances
    SET location='Discard',holder_player_id=NULL
    WHERE game_id=p_game_id AND holder_player_id=p_player_id AND location='Hand';
  INSERT INTO game_actions(game_id,player_id,type,payload)
    VALUES(p_game_id,p_player_id,'harmless',jsonb_build_object('reason',p_reason_code,'sourcePlayerId',p_source_player_id));
END
$procedure$;

-- Назначение: Запустить эффект оружия.
-- Как работает: Передаёт управление созданию решения защитника для указанной атаки.
CREATE OR REPLACE PROCEDURE game_internal.play_weapon_effect(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_attacker_player_id bigint,
  IN p_target_player_id bigint,
  IN p_card_instance_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  CALL game_internal.create_weapon_reaction(p_game_id,p_effect_id,p_target_player_id);
END
$procedure$;

-- Назначение: Обработать истёкшее время действия.
-- Как работает: Проверяет текущую фазу хода, завершает действие или сброс и при необходимости начинает следующий ход.
CREATE OR REPLACE PROCEDURE game_internal.process_expired_turn(
  IN p_game_id bigint,
  IN p_turn_id bigint,
  IN p_processed_at timestamp with time zone
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  p bigint;
  excess integer;
BEGIN
  UPDATE turns
    SET end_requested=true
    WHERE id=p_turn_id AND game_id=p_game_id AND ended_at IS NULL
    RETURNING player_id INTO p;
  IF EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id AND status IN('Pending','Active')) THEN
    RETURN;
  END IF;
  SELECT greatest(0,count(*)-7) INTO excess
    FROM card_instances
    WHERE game_id=p_game_id AND holder_player_id=p AND location='Hand';
  CALL game_internal.auto_discard_excess(p_game_id,p,excess);
  CALL game_internal.finish_turn(p_game_id,p_turn_id);
END
$procedure$;

-- Назначение: Записать перемещение карты.
-- Как работает: Назначает порядок сброса и фиксирует открытие свойства.
CREATE OR REPLACE FUNCTION game_internal.record_public_card_move()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.location='Discard' AND (TG_OP='INSERT' OR OLD.location IS DISTINCT FROM NEW.location) THEN
    NEW.discard_order:=nextval('game_internal.discard_order_seq');
  ELSIF NEW.location<>'Discard' THEN
    NEW.discard_order:=NULL;
  END IF;
  IF NEW.location='Table' AND (TG_OP='INSERT' OR OLD.location IS DISTINCT FROM NEW.location) THEN
    INSERT INTO game_actions(game_id,player_id,type,payload)
      VALUES(NEW.game_id,NEW.holder_player_id,'property', jsonb_build_object('effectCode',(SELECT effect_code FROM cards
        WHERE id=NEW.card_id)));
  END IF;
  RETURN NEW;
END
$function$;

-- Назначение: Записать решение игрока.
-- Как работает: При завершении или истечении ответа добавляет публичное событие.
CREATE OR REPLACE FUNCTION game_internal.record_public_decision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status IN ('Resolved','Expired') AND OLD.status IS DISTINCT FROM NEW.status THEN
    INSERT INTO game_actions(game_id,player_id,type,payload)
      VALUES(NEW.game_id,NEW.player_id,'decision', jsonb_build_object('reason',CASE WHEN NEW.status='Expired'
        THEN 'timeout' ELSE NEW.choice END));
  END IF;
  RETURN NEW;
END
$function$;

-- Назначение: Записать розыгрыш карты.
-- Как работает: Добавляет в журнал открытый код эффекта и идентификатор цели.
CREATE OR REPLACE FUNCTION game_internal.record_public_effect()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  INSERT INTO game_actions(game_id,player_id,type,payload)
    VALUES(NEW.game_id,NEW.source_player_id,'card_played', jsonb_build_object('effectCode',NEW.effect_code,
      'targetPlayerId',NEW.payload->'targetPlayerId'));
  RETURN NEW;
END
$function$;

-- Назначение: Записать смену хода.
-- Как работает: Фиксирует начало и завершение хода в журнале.
CREATE OR REPLACE FUNCTION game_internal.record_public_turn()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF TG_OP='INSERT' THEN
    INSERT INTO game_actions(game_id,player_id,type,payload)
      VALUES(NEW.game_id,NEW.player_id,'turn_start','{}');
  ELSIF OLD.ended_at IS NULL AND NEW.ended_at IS NOT NULL THEN
    INSERT INTO game_actions(game_id,player_id,type,payload)
      VALUES(NEW.game_id,NEW.player_id,'turn_end','{}');
  END IF;
  RETURN NEW;
END
$function$;

-- Назначение: Записать изменение ресурсов.
-- Как работает: Сохраняет изменение чести или стойкости для отображения и анимаций.
CREATE OR REPLACE FUNCTION game_internal.record_resource_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM game_sessions WHERE id=NEW.game_id AND status='Active') THEN
    RETURN NEW;
  END IF;
  IF NEW.resilience_current IS DISTINCT FROM OLD.resilience_current THEN
    INSERT INTO game_actions(game_id,player_id,type,payload)
      VALUES(NEW.game_id,NEW.id,'resource_change', jsonb_build_object('resource','resilience','before',
        OLD.resilience_current,'after',NEW.resilience_current, 'delta',NEW.resilience_current-OLD.resilience_current));
  END IF;
  IF NEW.honor_tokens IS DISTINCT FROM OLD.honor_tokens THEN
    INSERT INTO game_actions(game_id,player_id,type,payload)
      VALUES(NEW.game_id,NEW.id,'resource_change', jsonb_build_object('resource','honor','before',OLD.honor_tokens,'after',
        NEW.honor_tokens, 'delta',NEW.honor_tokens-OLD.honor_tokens));
  END IF;
  RETURN NEW;
END
$function$;

-- Назначение: Восстановить обескровленного игрока.
-- Как работает: Если стойкость равна нулю, возвращает её к базовому значению персонажа.
CREATE OR REPLACE PROCEDURE game_internal.recover_player(IN p_game_id bigint, IN p_player_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE player_sessions ps
    SET resilience_current=c.base_resilience
    FROM characters c
    WHERE ps.id=p_player_id AND ps.game_id=p_game_id AND ps.character_id=c.id AND ps.resilience_current=0;
END
$procedure$;

-- Назначение: Вернуть сброс в колоду.
-- Как работает: Перемещает карты Discard в Deck и перемешивает полученную колоду.
CREATE OR REPLACE PROCEDURE game_internal.recycle_discard(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE card_instances
    SET location='Deck',holder_player_id=NULL
    WHERE game_id=p_game_id AND location='Discard';
  CALL game_internal.shuffle_deck(p_game_id);
END
$procedure$;

-- Назначение: Зафиксировать завершение хода.
-- Как работает: Отмечает end_requested и выбирает ожидание реакций либо фазу сброса.
CREATE OR REPLACE PROCEDURE game_internal.request_turn_end(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE turns
    SET end_requested=true, phase=CASE WHEN EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id
      AND status IN('Pending','Active')) THEN 'WaitingReaction' ELSE 'Discard' END
    WHERE id=p_turn_id AND game_id=p_game_id;
  CALL game_internal.reset_action_deadline(p_game_id);
END
$procedure$;

-- Назначение: Найти активного участника партии.
-- Как работает: Читает player_sessions по партии и пользователю; при отсутствии участия выдаёт ошибку доступа.
CREATE OR REPLACE FUNCTION game_internal.require_player(p_game_id bigint, p_user_id bigint)
RETURNS bigint
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_player_id bigint;
BEGIN
  SELECT id INTO v_player_id
    FROM player_sessions
    WHERE game_id=p_game_id AND user_id=p_user_id AND is_active;
  IF v_player_id IS NULL THEN
    RAISE EXCEPTION 'Player is not a member of this game' USING ERRCODE='42501';
  END IF;
  RETURN v_player_id;
END
$function$;

-- Назначение: Начать новый таймер действия.
-- Как работает: Читает длительность из настроек партии и обновляет deadline_at текущего хода.
CREATE OR REPLACE PROCEDURE game_internal.reset_action_deadline(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE turns t
    SET deadline_at=CURRENT_TIMESTAMP+make_interval(secs=>gs.turn_duration_seconds)
    FROM game_sessions gs
    WHERE t.id=game_internal.current_turn_id(p_game_id) AND gs.id=p_game_id AND gs.status='Active' AND t.ended_at IS NULL
      AND t.phase IN ('Play','Discard');
END
$procedure$;

-- Назначение: Применить выбранный ответ.
-- Как работает: Проверяет тип решения, вызывает обработчик реакции или действия и переводит очередь к следующему шагу.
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

-- Назначение: Разрешить ответ защитника.
-- Как работает: При parry проверяет и сбрасывает карту защиты; при accept применяет попадание, затем закрывает решение.
CREATE OR REPLACE PROCEDURE game_internal.resolve_weapon_reaction(
  IN p_game_id bigint,
  IN p_decision_id bigint,
  IN p_choice text,
  IN p_defense_card_instance_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  d pending_decisions%ROWTYPE;
BEGIN
  SELECT * INTO d
    FROM pending_decisions
    WHERE id=p_decision_id AND game_id=p_game_id FOR UPDATE;
  IF d.status<>'Active' THEN
    RAISE EXCEPTION 'Decision is not active' USING ERRCODE='P0001';
  END IF;
  IF p_choice='parry' THEN IF p_defense_card_instance_id IS NULL OR NOT EXISTS(SELECT 1 FROM card_instances ci
    JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_defense_card_instance_id AND ci.holder_player_id=d.player_id
    AND ci.location='Hand' AND c.effect_code='parry') THEN
    RAISE EXCEPTION 'Defense card required' USING ERRCODE='22023';
  END IF;
  UPDATE card_instances
    SET location='Discard',holder_player_id=NULL
    WHERE id=p_defense_card_instance_id;
ELSIF p_choice='accept' THEN
  CALL game_internal.apply_weapon_hit(p_game_id,d.effect_id);
ELSE
  RAISE EXCEPTION 'Invalid choice' USING ERRCODE='22023';
END IF;
UPDATE pending_decisions
  SET status='Resolved',choice=p_choice,chosen_card_instance_id=p_defense_card_instance_id,resolved_at=CURRENT_TIMESTAMP
  WHERE id=p_decision_id;
END
$procedure$;

-- Назначение: Выполнить фазу добора.
-- Как работает: Определяет число карт с учётом способности персонажа, добирает их и переводит ход в фазу Play.
CREATE OR REPLACE PROCEDURE game_internal.run_draw_phase(IN p_game_id bigint, IN p_turn_id bigint, IN p_player_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  n integer:=2;
BEGIN
  IF EXISTS(SELECT 1 FROM player_sessions ps JOIN characters c ON c.id=ps.character_id WHERE ps.id=p_player_id
    AND c.ability_code='hideyoshi') THEN
    n:=3;
  END IF;
  CALL game_internal.draw_cards(p_game_id,p_player_id,n,'turn_draw');
  UPDATE turns
    SET phase='Play'
    WHERE id=p_turn_id AND game_id=p_game_id;
END
$procedure$;

-- Назначение: Перемешать колоду.
-- Как работает: Случайным образом перенумеровывает позиции карт, находящихся в Deck.
CREATE OR REPLACE PROCEDURE game_internal.shuffle_deck(IN p_game_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  WITH shuffled AS (SELECT id,row_number() OVER(ORDER BY random()) pos FROM card_instances WHERE game_id=p_game_id
    AND location='Deck') UPDATE card_instances ci
    SET position=s.pos
    FROM shuffled s
    WHERE ci.id=s.id;
END
$procedure$;

-- Назначение: Передать жетоны чести.
-- Как работает: Проверяет сумму, уменьшает честь источника, при наличии получателя увеличивает его честь и пишет событие.
CREATE OR REPLACE PROCEDURE game_internal.transfer_honor(
  IN p_game_id bigint,
  IN p_from_player_id bigint,
  IN p_to_player_id bigint,
  IN p_amount integer,
  IN p_reason_code text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  remaining integer;
  from_team text;
  to_team text;
BEGIN
  IF p_amount<=0 THEN
    RAISE EXCEPTION 'amount must be positive' USING ERRCODE='22023';
  END IF;
  UPDATE player_sessions
    SET honor_tokens=greatest(0,honor_tokens-p_amount)
    WHERE id=p_from_player_id AND game_id=p_game_id
    RETURNING honor_tokens,CASE WHEN role IN ('Shogun','Samurai') THEN 'shogun' WHEN role='Ninja' THEN 'ninja'
      ELSE 'ronin' END INTO remaining,from_team;
  IF p_to_player_id IS NOT NULL THEN UPDATE player_sessions SET honor_tokens=honor_tokens+p_amount WHERE id=p_to_player_id
    AND game_id=p_game_id RETURNING CASE WHEN role IN ('Shogun','Samurai') THEN 'shogun' WHEN role='Ninja' THEN
    'ninja' ELSE 'ronin' END INTO to_team;
  END IF;
  INSERT INTO game_actions(game_id,player_id,type,payload)
    VALUES(p_game_id,p_from_player_id,'honor_transfer',jsonb_build_object('fromPlayerId',p_from_player_id, 'toPlayerId',
      p_to_player_id,'amount',p_amount,'reason',p_reason_code));
  IF remaining=0 AND p_reason_code='defeated' AND p_from_player_id<>p_to_player_id AND from_team=to_team
    AND from_team IN ('shogun','ninja') THEN
    CALL game_internal.finish_game(p_game_id,'honor_depleted',CURRENT_TIMESTAMP,from_team);
  ELSE
    CALL game_internal.check_game_finished(p_game_id,p_from_player_id,'honor_depleted');
  END IF;
END
$procedure$;

-- Назначение: Проверить право запустить партию.
-- Как работает: Блокирует комнату, проверяет хоста, статус ожидания и допустимое число участников.
CREATE OR REPLACE PROCEDURE game_internal.validate_game_start(IN p_game_id bigint, IN p_actor_user_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  v_game game_sessions%ROWTYPE;
  v_count integer;
BEGIN
  SELECT * INTO v_game
    FROM game_sessions
    WHERE id=p_game_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002';
  END IF;
  IF v_game.host_user_id<>p_actor_user_id THEN
    RAISE EXCEPTION 'Only host can start game' USING ERRCODE='42501';
  END IF;
  IF v_game.status<>'Waiting' THEN
    RAISE EXCEPTION 'Game is not waiting' USING ERRCODE='P0001';
  END IF;
  SELECT count(*) INTO v_count
    FROM player_sessions
    WHERE game_id=p_game_id AND is_active;
  IF v_count<4 OR v_count>7 THEN
    RAISE EXCEPTION 'Game requires 4 to 7 players' USING ERRCODE='22023';
  END IF;
END
$procedure$;
