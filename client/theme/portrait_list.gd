# portrait_list.gd – seznam portrétů v client/theme/portraits (generuje tools/make_portraits.gd, needitovat).
class_name PortraitList
extends RefCounted

const IDS := [
	"m_bandit", "m_bugbear_warrior", "m_cultist", "m_dire_wolf", "m_giant_rat", "m_goblin_warrior",
	"m_guard", "m_hobgoblin_warrior", "m_ogre", "m_skeleton", "m_tough", "m_wolf",
	"m_zombie", "npc_bylinkarka_f", "npc_bylinkarka_m", "npc_dratenik_f", "npc_dratenik_m", "npc_hornik_f",
	"npc_hornik_m", "npc_hostinsky_f", "npc_hostinsky_m", "npc_knez_f", "npc_knez_m", "npc_kovar_f",
	"npc_kovar_m", "npc_kupec_f", "npc_kupec_m", "npc_lovec_f", "npc_lovec_m", "npc_mlynar_f",
	"npc_mlynar_m", "npc_pastyr_f", "npc_pastyr_m", "npc_pisar_f", "npc_pisar_m", "npc_prevoznik_f",
	"npc_prevoznik_m", "npc_strazny_f", "npc_strazny_m", "npc_tulak_f", "npc_tulak_m", "npc_zlodej_f",
	"npc_zlodej_m", "pc_dwarf_cleric_f", "pc_dwarf_cleric_m", "pc_dwarf_fighter_f", "pc_dwarf_fighter_m", "pc_dwarf_rogue_f",
	"pc_dwarf_rogue_m", "pc_dwarf_wizard_f", "pc_dwarf_wizard_m", "pc_elf_cleric_f", "pc_elf_cleric_m", "pc_elf_fighter_f",
	"pc_elf_fighter_m", "pc_elf_rogue_f", "pc_elf_rogue_m", "pc_elf_wizard_f", "pc_elf_wizard_m", "pc_halfling_cleric_f",
	"pc_halfling_cleric_m", "pc_halfling_fighter_f", "pc_halfling_fighter_m", "pc_halfling_rogue_f", "pc_halfling_rogue_m", "pc_halfling_wizard_f",
	"pc_halfling_wizard_m", "pc_human_cleric_f", "pc_human_cleric_m", "pc_human_fighter_f", "pc_human_fighter_m", "pc_human_rogue_f",
	"pc_human_rogue_m", "pc_human_wizard_f", "pc_human_wizard_m", "pc_orc_cleric_f", "pc_orc_cleric_m", "pc_orc_fighter_f",
	"pc_orc_fighter_m", "pc_orc_rogue_f", "pc_orc_rogue_m", "pc_orc_wizard_f", "pc_orc_wizard_m",
]
