\set ON_ERROR_STOP on
BEGIN;
DO $test$
DECLARE
  r jsonb;
  u1 bigint; u2 bigint; u3 bigint; u4 bigint; u5 bigint; u6 bigint; u7 bigint;
  g bigint; p1 bigint; p2 bigint; p3 bigint; p4 bigint;
  n integer; shogun_user bigint;
BEGIN
  CALL auth_api.register_user('smoke_a','Smoke A','hash-placeholder-long-enough-001',r); u1:=(r->>'id')::bigint;
  CALL auth_api.register_user('smoke_b','Smoke B','hash-placeholder-long-enough-002',r); u2:=(r->>'id')::bigint;
  CALL auth_api.register_user('smoke_c','Smoke C','hash-placeholder-long-enough-003',r); u3:=(r->>'id')::bigint;
  CALL auth_api.register_user('smoke_d','Smoke D','hash-placeholder-long-enough-004',r); u4:=(r->>'id')::bigint;

  CALL game_api.create_game(u1,4::smallint,'00000000-0000-0000-0000-000000000001'::uuid,r);
  g:=(r->>'gameId')::bigint; p1:=(r->>'playerId')::bigint;
  CALL game_api.join_game(g,u2,'00000000-0000-0000-0000-000000000002'::uuid,r); p2:=(r->>'playerId')::bigint;
  CALL game_api.join_game(g,u3,'00000000-0000-0000-0000-000000000003'::uuid,r); p3:=(r->>'playerId')::bigint;
  CALL game_api.join_game(g,u4,'00000000-0000-0000-0000-000000000004'::uuid,r); p4:=(r->>'playerId')::bigint;
  IF r->>'status'<>'active' THEN RAISE EXCEPTION 'Autostart failed: %',r; END IF;

  SELECT count(*) INTO n FROM player_sessions WHERE game_id=g AND role IS NOT NULL AND character_id IS NOT NULL;
  IF n<>4 THEN RAISE EXCEPTION 'Role/character assignment failed: %',n; END IF;
  SELECT count(*) INTO n FROM turns WHERE game_id=g AND ended_at IS NULL;
  IF n<>1 THEN RAISE EXCEPTION 'Active turn count invalid: %',n; END IF;
  CALL game_api.get_state(g,u1,r);
  IF jsonb_array_length(r->'players')<>4 THEN RAISE EXCEPTION 'State projection failed: %',r; END IF;
  CALL game_api.list_games('active',20,0,r);
  IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'items') item WHERE (item->>'gameId')::bigint=g) THEN RAISE EXCEPTION 'Game list failed'; END IF;
  SELECT user_id INTO shogun_user FROM player_sessions WHERE game_id=g AND role='Shogun';
  CALL game_api.end_turn(g,shogun_user,'00000000-0000-0000-0000-000000000005'::uuid,r);
  SELECT count(*) INTO n FROM turns WHERE game_id=g;
  IF n<>2 THEN RAISE EXCEPTION 'Turn advance failed: %',n; END IF;
  RAISE NOTICE 'Smoke passed: game %, players %, cards %',g,4,(SELECT count(*) FROM card_instances WHERE game_id=g);

  CALL auth_api.register_user('smoke_e','Smoke E','hash-placeholder-long-enough-005',r); u5:=(r->>'id')::bigint;
  CALL auth_api.register_user('smoke_f','Smoke F','hash-placeholder-long-enough-006',r); u6:=(r->>'id')::bigint;
  CALL auth_api.register_user('smoke_g','Smoke G','hash-placeholder-long-enough-007',r); u7:=(r->>'id')::bigint;
  CALL game_api.create_game(u1,7::smallint,'00000000-0000-0000-0000-000000000011'::uuid,r); g:=(r->>'gameId')::bigint;
  CALL game_api.join_game(g,u2,'00000000-0000-0000-0000-000000000012'::uuid,r);
  CALL game_api.join_game(g,u3,'00000000-0000-0000-0000-000000000013'::uuid,r);
  CALL game_api.join_game(g,u4,'00000000-0000-0000-0000-000000000014'::uuid,r);
  CALL game_api.join_game(g,u5,'00000000-0000-0000-0000-000000000015'::uuid,r);
  CALL game_api.join_game(g,u6,'00000000-0000-0000-0000-000000000016'::uuid,r);
  CALL game_api.join_game(g,u7,'00000000-0000-0000-0000-000000000017'::uuid,r);
  SELECT count(*) INTO n FROM player_sessions WHERE game_id=g AND role IS NOT NULL AND character_id IS NOT NULL;
  IF n<>7 THEN RAISE EXCEPTION 'Seven-player assignment failed: %',n; END IF;
  RAISE NOTICE 'Seven-player start passed: game %',g;
END
$test$;
ROLLBACK;
