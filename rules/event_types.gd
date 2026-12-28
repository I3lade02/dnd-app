# event_types.gd – konstanty typů událostí v append-only logu (kap. 3.4 zadání).
# Událost: {seq, ts, group, type, data, vis}; vis: "all" | "dm" | "player:<uid>" | "dm+player:<uid>".
class_name EventTypes
extends RefCounted

# Souboj
const COMBAT_STARTED := "combat_started"
const COMBAT_ENDED := "combat_ended"
const COMBATANT_ADDED := "combatant_added"
const COMBATANT_REMOVED := "combatant_removed"
const INITIATIVE_SET := "initiative_set"
const INITIATIVE_REORDERED := "initiative_reordered"
const ROUND_STARTED := "round_started"
const TURN_STARTED := "turn_started"
const TURN_ENDED := "turn_ended"
# Pohyb
const MOVED := "moved"
const FORCED_MOVEMENT := "forced_movement"
const RIDE_STARTED := "ride_started"     # {creature_id, mount_id, pos, ride_n} – nasedl (viz Riding)
const RIDE_ENDED := "ride_ended"         # {creature_id, mount_id, to, fell} – sesedl nebo spadl
const MOUNT_READY := "mount_ready"       # {creature_id, move, turn_id, round, full} – oř hraje v jezdcově tahu
# Hody a výsledky
const ROLL := "roll"
const ATTACK_DECLARED := "attack_declared"
const ATTACK_RESOLVED := "attack_resolved"
const SAVE_RESOLVED := "save_resolved"
const CHECK_RESOLVED := "check_resolved"
const ACTION_TAKEN := "action_taken"
const SPELL_CAST := "spell_cast"
# Životy
const DAMAGE_APPLIED := "damage_applied"
const HEALED := "healed"
const TEMP_HP_SET := "temp_hp_set"
const DROPPED_TO_ZERO := "dropped_to_zero"
const STABILIZED := "stabilized"
const DEATH_SAVE_RECORDED := "death_save_recorded"
const DIED := "died"
const REVIVED := "revived"
# Stavy a efekty
const CONDITION_ADDED := "condition_added"
const CONDITION_REMOVED := "condition_removed"
const EFFECT_ADDED := "effect_added"
const EFFECT_REMOVED := "effect_removed"
const SHAPE_CHANGED := "shape_changed"   # {creature_id, form, name, fields{}} – Wild Shape; form "" = původní podoba
const CONCENTRATION_STARTED := "concentration_started"
const CONCENTRATION_ENDED := "concentration_ended"
# Zdroje
const RESOURCE_SPENT := "resource_spent"
const RESOURCE_RESTORED := "resource_restored"
const TURN_FLAG_SET := "turn_flag_set"
# Reakce a výzvy
const REACTION_PROMPTED := "reaction_prompted"
const REACTION_ANSWERED := "reaction_answered"
# DM
const DM_OVERRIDE := "dm_override"
const UNDO := "undo"
const ROLL_REQUESTED := "roll_requested"
const HIDDEN_CHANGED := "hidden_changed"
const DOOR_CHANGED := "door_changed"
const ZONE_ADDED := "zone_added"         # {zone} – oblast kouzla zůstává na mapě (viz Zones)
const ZONE_REMOVED := "zone_removed"     # {zone_id, reason}
const LIGHT_SET := "light_set"           # {creature_id, light{kind, bright, dim…} | {}} – nesené světlo
const MAP_LIGHT := "map_light"           # {light{ambient, sources}} – osvětlení mapy souboje
const SETTING_CHANGED := "setting_changed"
const DICE_MODE_SET := "dice_mode_set"
const NOTE := "note"
const HP_MAX_CHANGED := "hp_max_changed"   # {target_id, hp_max_before, hp_max_after, hp_before, hp_after, reason}

# Události, které mění jen souboj (pro částečné posílání stavu klientům).
const COMBAT_SCOPE := [COMBAT_STARTED, COMBATANT_ADDED, COMBATANT_REMOVED, INITIATIVE_SET,
	INITIATIVE_REORDERED, ROUND_STARTED, TURN_STARTED, TURN_ENDED, MOVED, FORCED_MOVEMENT, RIDE_STARTED, RIDE_ENDED, MOUNT_READY, ROLL,
	ATTACK_DECLARED, ATTACK_RESOLVED, SAVE_RESOLVED, CHECK_RESOLVED, ACTION_TAKEN, SPELL_CAST,
	DAMAGE_APPLIED, HEALED, TEMP_HP_SET, DROPPED_TO_ZERO, STABILIZED, DEATH_SAVE_RECORDED, DIED, REVIVED,
	CONDITION_ADDED, CONDITION_REMOVED, EFFECT_ADDED, EFFECT_REMOVED, CONCENTRATION_STARTED,
	CONCENTRATION_ENDED, RESOURCE_SPENT, RESOURCE_RESTORED, TURN_FLAG_SET, REACTION_PROMPTED,
	REACTION_ANSWERED, DM_OVERRIDE, HIDDEN_CHANGED, DOOR_CHANGED, LIGHT_SET, MAP_LIGHT, ZONE_ADDED, ZONE_REMOVED, SETTING_CHANGED, DICE_MODE_SET, NOTE, HP_MAX_CHANGED]
