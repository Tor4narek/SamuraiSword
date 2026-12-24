-- Run against a migrated disposable PostgreSQL database. All fixtures roll back.
BEGIN;
DO $$
DECLARE
  gid bigint; uid bigint; ids bigint[]; i integer; scenario integer;
  roles text[]:=ARRAY['Shogun','Samurai','Ninja','Ninja'];
  scores jsonb; team_score integer;
BEGIN
  FOR scenario IN 1..4 LOOP
    ids:=ARRAY[]::bigint[];
    FOR i IN 1..4 LOOP
      INSERT INTO users(login,name,password_hash)
        VALUES('qa2_'||substr(md5(random()::text),1,16),'QA '||i,'test') RETURNING id INTO uid;
      IF i=1 THEN
        INSERT INTO game_sessions(host_user_id,join_code,status,player_count,max_players)
          VALUES(uid,substr(md5(random()::text),1,6),'Active',4,4) RETURNING id INTO gid;
      END IF;
      INSERT INTO player_sessions(game_id,user_id,role,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted)
        VALUES(gid,uid,roles[i],i,3,5,false,false) RETURNING id INTO uid;
      ids:=array_append(ids,uid);
    END LOOP;
    IF scenario=1 THEN
      -- Earlier allied defeat, then the last honor is lost on deck recycling.
      CALL game_internal.transfer_honor(gid,ids[2],ids[1],1,'defeated');
      UPDATE player_sessions SET honor_tokens=1 WHERE id=ids[2];
      INSERT INTO card_instances(game_id,card_id,location)
        SELECT gid,id,'Discard' FROM cards ORDER BY id LIMIT 1;
      CALL game_internal.draw_cards(gid,ids[1],1,'test');
      scores:=game_internal.build_scores(gid);
      SELECT (x->>'score')::integer INTO team_score FROM jsonb_array_elements(
        (SELECT scores_json->'teamScores' FROM game_results WHERE game_id=gid)) x WHERE x->>'team'='shogun';
      IF team_score<>3 OR team_score IS NULL THEN RAISE EXCEPTION 'Deck exhaustion score: %',team_score; END IF;
    ELSIF scenario IN (2,3) THEN
      UPDATE player_sessions SET honor_tokens=1 WHERE id=ids[2];
      CALL game_internal.transfer_honor(gid,ids[2],CASE WHEN scenario=2 THEN ids[1] ELSE ids[3] END,1,'defeated');
      SELECT (x->>'score')::integer INTO team_score FROM game_results r,
        LATERAL jsonb_array_elements(r.scores_json->'teamScores') x
        WHERE r.game_id=gid AND x->>'team'='shogun';
      IF team_score<>(CASE WHEN scenario=2 THEN 1 ELSE 3 END) OR team_score IS NULL THEN
        RAISE EXCEPTION 'Defeat scenario % score: %',scenario,team_score;
      END IF;
      SELECT (x->>'score')::integer INTO team_score FROM game_results r,
        LATERAL jsonb_array_elements(r.scores_json->'teamScores') x
        WHERE r.game_id=gid AND x->>'team'='ninja';
      IF team_score<>(CASE WHEN scenario=2 THEN 6 ELSE 7 END) OR team_score IS NULL THEN
        RAISE EXCEPTION 'Defeat scenario % ninja score: %',scenario,team_score;
      END IF;
    ELSE
      UPDATE player_sessions SET honor_tokens=CASE WHEN id=ids[1] THEN 2 WHEN id=ids[2] THEN 1 ELSE 2 END
        WHERE game_id=gid;
      scores:=game_internal.build_final_scores(gid,NULL);
      IF scores->>'winnerTeam'<>'ninja' THEN RAISE EXCEPTION 'Tie winner: %',scores; END IF;
    END IF;
  END LOOP;
END $$;
ROLLBACK;
