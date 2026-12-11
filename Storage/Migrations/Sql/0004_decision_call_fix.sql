-- PostgreSQL CALL arguments cannot contain subqueries.

CREATE OR REPLACE PROCEDURE game_internal.resolve_decision_effect(IN p_game_id bigint, IN p_decision_id bigint, IN p_choice text, IN p_card_instance_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d pending_decisions%ROWTYPE; source_id bigint;
BEGIN SELECT * INTO d FROM pending_decisions WHERE id=p_decision_id AND game_id=p_game_id FOR UPDATE;
IF NOT FOUND OR d.status<>'Active' THEN RAISE EXCEPTION 'Active decision not found' USING ERRCODE='P0002'; END IF;
IF NOT (d.allowed_choices ? p_choice) THEN RAISE EXCEPTION 'Choice is not allowed' USING ERRCODE='22023'; END IF;
SELECT source_player_id INTO source_id FROM pending_effects WHERE id=d.effect_id;
IF d.kind='weapon_reaction' THEN CALL game_internal.resolve_weapon_reaction(p_game_id,p_decision_id,p_choice,p_card_instance_id);
ELSIF d.kind='battle_cry' THEN
  IF p_choice='parry' THEN
    IF p_card_instance_id IS NULL OR NOT EXISTS(SELECT 1 FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.holder_player_id=d.player_id AND ci.location='Hand' AND c.effect_code='parry') THEN RAISE EXCEPTION 'Defense card required' USING ERRCODE='22023'; END IF;
    UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id=p_card_instance_id;
  ELSE CALL game_internal.apply_wounds(p_game_id,source_id,d.player_id,1,'battle_cry'); END IF;
  UPDATE pending_decisions SET status='Resolved',choice=p_choice,chosen_card_instance_id=p_card_instance_id,resolved_at=CURRENT_TIMESTAMP WHERE id=p_decision_id;
ELSIF d.kind='jujutsu' THEN
  IF p_choice='discard_weapon' THEN
    IF p_card_instance_id IS NULL OR NOT EXISTS(SELECT 1 FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.holder_player_id=d.player_id AND ci.location='Hand' AND c.type='Weapon') THEN RAISE EXCEPTION 'Weapon card required' USING ERRCODE='22023'; END IF;
    UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id=p_card_instance_id;
  ELSE CALL game_internal.apply_wounds(p_game_id,source_id,d.player_id,1,'jujutsu'); END IF;
  UPDATE pending_decisions SET status='Resolved',choice=p_choice,chosen_card_instance_id=p_card_instance_id,resolved_at=CURRENT_TIMESTAMP WHERE id=p_decision_id;
  IF NOT EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=d.player_id AND location='Hand') THEN
    CALL game_internal.make_harmless(p_game_id,d.player_id,source_id,'empty_hand');
    CALL game_internal.transfer_honor(p_game_id,d.player_id,source_id,1,'defeated');
  END IF;
ELSE RAISE EXCEPTION 'Unsupported decision kind' USING ERRCODE='22023'; END IF;
CALL game_internal.continue_effect_queue(p_game_id,d.effect_id); END $$;
