-- Avoid ambiguous card_id reference in PL/pgSQL.

CREATE OR REPLACE PROCEDURE game_internal.close_pending_effect(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_card_instance_id bigint;
BEGIN UPDATE pending_effects SET status='Resolved',resolved_at=CURRENT_TIMESTAMP WHERE id=p_effect_id AND game_id=p_game_id RETURNING card_instance_id INTO v_card_instance_id;
UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id=v_card_instance_id AND location='Resolving';
UPDATE turns SET phase=CASE WHEN end_requested THEN 'Discard' ELSE 'Play' END WHERE id=game_internal.current_turn_id(p_game_id); END $$;
