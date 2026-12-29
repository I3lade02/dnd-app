# derive_portraits.py – portréty silnějších monster odvozené z hotových obrázků (přebarvení, zesvětlení, zrcadlení), aby každé mělo
# vlastní tvář i bez dalšího generování. Kdo má později vlastní obrázek z tools/make_portraits.gd, tomu ho tenhle skript nepřepíše (--force).
#   python3 tools/derive_portraits.py [--force]      (potřebuje Pillow a numpy), pak make_portraits.gd a --import
import os, sys
import numpy as np
from PIL import Image, ImageDraw

DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "theme", "portraits")
R, W, H = "m_red_dragon_wyrmling", "m_white_dragon_wyrmling", "m_hill_giant"
# id: (zdroj, {hue: cílový odstín 0–360 | rot: posun, sat, val, gray, flip, zoom})
MAP = {
    "young_red_dragon": (R, dict(flip=1)), "adult_red_dragon": (R, dict(zoom=1.25, val=0.85, sat=1.1)),
    "young_white_dragon": (W, dict(flip=1)), "adult_white_dragon": (W, dict(zoom=1.25, val=0.85)),
    "young_black_dragon": (R, dict(flip=1, sat=0.15, val=0.5)), "adult_black_dragon": (R, dict(zoom=1.25, sat=0.12, val=0.42)),
    "young_green_dragon": (R, dict(flip=1, rot=115, sat=0.75, val=0.85)), "adult_green_dragon": (R, dict(zoom=1.25, rot=125, sat=0.7, val=0.7)),
    "young_blue_dragon": (R, dict(flip=1, rot=218, sat=0.85, val=0.95)), "adult_blue_dragon": (R, dict(zoom=1.25, rot=225, sat=0.85, val=0.8)),
    "young_gold_dragon": (R, dict(rot=44, sat=0.95, val=1.35)), "young_brass_dragon": (R, dict(rot=36, sat=0.6, val=1.2)),
    "young_copper_dragon": (R, dict(rot=20, sat=0.75, val=1.1)), "young_bronze_dragon": (R, dict(rot=58, sat=0.45, val=0.95)),
    "young_silver_dragon": (W, dict(sat=0.2, val=0.8)), "half_dragon": ("pc_dragonborn_fighter_m", dict(flip=1)),
    "wyvern": ("m_pseudodragon", dict(flip=1, sat=0.45, val=0.75, zoom=1.1)),
    "iron_golem": ("m_animated_armor", dict(flip=1, sat=0.3, val=0.55, rot=180)), "shield_guardian": ("m_animated_armor", dict(flip=1, hue=32, addsat=0.45, val=0.85)),
    "clay_golem": ("m_earth_elemental", dict(flip=1, hue=16, addsat=0.25)), "stone_golem": ("m_earth_elemental", dict(sat=0.1, val=0.9)),
    "water_elemental": ("m_fire_elemental", dict(rot=185, val=0.85, sat=0.8)), "air_elemental": ("m_fire_elemental", dict(flip=1, rot=175, sat=0.18, val=0.95)),
    "invisible_stalker": ("m_wraith", dict(flip=1, val=1.7, sat=0.4)), "salamander": ("m_giant_lizard", dict(hue=12, addsat=0.55)),
    "behir": ("m_giant_lizard", dict(flip=1, hue=222, addsat=0.45)), "bulette": ("m_giant_lizard", dict(flip=1, sat=0.15, val=0.75, zoom=1.2)),
    "djinni": ("pc_goliath_fighter_m", dict(hue=205, addsat=0.4)), "efreeti": ("pc_goliath_fighter_m", dict(flip=1, hue=8, addsat=0.55, val=0.9)),
    "stone_giant": ("pc_goliath_rogue_m", dict(sat=0.35)), "cloud_giant": ("pc_goliath_wizard_f", dict(hue=210, addsat=0.12, val=1.15)),
    "storm_giant": ("pc_goliath_cleric_m", dict(hue=262, addsat=0.22, val=0.95)),
    "frost_giant": (H, dict(flip=1, hue=205, addsat=0.2, val=1.1)), "fire_giant": (H, dict(hue=10, addsat=0.35, val=0.85)),
    "oni": ("m_ogre", dict(flip=1, hue=225, addsat=0.4)),
    "vrock": ("m_vulture", dict(flip=1, sat=0.5, val=0.85)), "hezrou": ("m_giant_toad", dict(flip=1, rot=250, val=0.8)), "glabrezu": ("m_hell_hound", dict(flip=1, rot=275, val=0.95)),
    "horned_devil": ("m_gargoyle", dict(hue=4, addsat=0.6, val=0.85)), "bone_devil": ("m_gargoyle", dict(flip=1, hue=44, addsat=0.28, val=1.05)),
    "barbed_devil": ("m_quasit", dict(flip=1, rot=300, val=0.9)), "chain_devil": ("m_mummy", dict(flip=1, sat=0.25, val=0.8)),
    "erinyes": ("pc_tiefling_fighter_f", dict(flip=1)), "succubus": ("pc_tiefling_rogue_f", dict(flip=1)),
    "deva": ("pc_human_cleric_f", dict(flip=1, val=1.12)), "lamia": ("pc_elf_rogue_f", dict(flip=1, hue=35, addsat=0.15)),
    "night_hag": ("m_ghast", dict(flip=1, rot=190, val=0.9)), "medusa": ("m_cultist_fanatic", dict(flip=1, hue=105, addsat=0.3, val=0.9)),
    "mage": ("pc_human_wizard_f", dict(flip=1)), "archmage": ("pc_human_wizard_m", dict(flip=1)), "assassin": ("m_spy", dict(flip=1, val=0.75, zoom=1.15)),
    "pirate_captain": ("m_pirate", dict(flip=1, zoom=1.1)), "vampire": ("pc_elf_wizard_m", dict(flip=1, sat=0.35, val=0.9)),
    "vampire_spawn": ("pc_human_rogue_m", dict(flip=1, sat=0.3, val=0.85)), "ghost": ("m_specter", dict(flip=1, sat=0.35, val=1.1)),
    "werebear": ("m_brown_bear", dict(flip=1, val=0.85)), "weretiger": ("m_tiger", dict(flip=1, sat=0.8)), "wereboar": ("m_giant_boar", dict(flip=1)),
    "giant_ape": ("m_ape", dict(flip=1, hue=18, addsat=0.2, zoom=1.15)), "giant_crocodile": ("m_crocodile", dict(flip=1, val=0.75)),
    "tyrannosaurus_rex": ("m_allosaurus", dict(flip=1, hue=28, addsat=0.12, val=0.9, zoom=1.1)), "triceratops": ("m_rhinoceros", dict(flip=1, hue=70, addsat=0.12)),
    "chimera": ("m_lion", dict(flip=1, rot=-20, val=0.85)), "gorgon": ("m_minotaur", dict(flip=1, hue=205, addsat=0.12, sat=0.3, val=1.1)),
    "roc": ("m_giant_eagle", dict(flip=1, val=0.75, sat=0.7)), "remorhaz": ("m_giant_centipede", dict(flip=1, rot=195)),
    "drider": ("m_ettercap", dict(flip=1, sat=0.5, val=0.8)), "cloaker": ("m_bat", dict(flip=1, sat=0.3, val=0.6)), "chuul": ("m_giant_crab", dict(flip=1, rot=-60, val=0.8)),
    "hydra": ("m_venomous_snake", dict(flip=1, rot=70, val=0.8)), "couatl": ("m_venomous_snake", dict(rot=205, sat=1.3)),
    "spirit_naga": ("m_giant_venomous_snake", dict(flip=1, rot=235)), "guardian_naga": ("m_constrictor_snake", dict(flip=1, hue=48, addsat=0.3, val=1.15)),
    "unicorn": ("m_otherworldly_steed", dict(flip=1)), "aboleth": ("m_octopus", dict(flip=1, rot=170, val=0.75)),
}


def make(src, hue=None, rot=0.0, sat=1.0, val=1.0, addsat=0.0, flip=0, zoom=1.0):
    img = Image.open(os.path.join(DIR, src + ".jpg")).convert("RGB")
    if flip:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)
    if zoom != 1.0:
        s = int(img.width / zoom)
        x = (img.width - s) // 2
        y = max(0, int((img.height - s) * 0.3))
        img = img.crop((x, y, x + s, y + s)).resize((384, 384), Image.LANCZOS)
    a = np.asarray(img).astype(float)
    # Pozadí je všude stejné tmavé břidlicové: maska = jak moc se políčko od něj liší.
    bg = np.median(np.concatenate([a[:14, :14].reshape(-1, 3), a[:14, -14:].reshape(-1, 3)]), axis=0)
    mask = np.clip((np.abs(a - bg).sum(axis=2) - 26) / 40.0, 0, 1)[..., None]
    h, s, v = [x.astype(float) for x in np.moveaxis(np.asarray(img.convert("HSV")), 2, 0)]
    h = np.full_like(h, hue / 360.0 * 255.0) if hue is not None else (h + rot / 360.0 * 255.0) % 255.0
    out = np.stack([h, np.clip(s * sat + addsat * 255.0 * (1 - s / 255.0), 0, 255), np.clip(v * val, 0, 255)], axis=2).astype(np.uint8)
    b = np.asarray(Image.fromarray(out, "HSV").convert("RGB")).astype(float)
    return Image.fromarray(np.clip(a * (1 - mask) + b * mask, 0, 255).astype(np.uint8))


def horn(img):
    # Jednorožci přidá roh (kůň, ze kterého je odvozený, ho nemá).
    big = Image.new("RGBA", (1536, 1536), (0, 0, 0, 0))
    d = ImageDraw.Draw(big)
    ax, ay, bx, by, tx, ty = 985, 385, 1065, 440, 1330, 60
    for i in range(60):
        f, g = i / 60.0, (i + 1) / 60.0
        p = [(ax + (tx - ax) * f, ay + (ty - ay) * f), (bx + (tx - bx) * f, by + (ty - by) * f), (bx + (tx - bx) * g, by + (ty - by) * g), (ax + (tx - ax) * g, ay + (ty - ay) * g)]
        c = 232 if (i // 4) % 2 else 196
        d.polygon(p, fill=(c, int(c * 0.95), int(c * 0.8), 255))
    img.paste(big.resize(img.size, Image.LANCZOS), (0, 0), big.resize(img.size, Image.LANCZOS))


def main():
    done = 0
    for mid, (src, kw) in MAP.items():
        to = os.path.join(DIR, "m_%s.jpg" % mid)
        if os.path.exists(to) and "--force" not in sys.argv:
            continue
        img = make(src, **kw)
        if mid == "unicorn":
            horn(img)
        img.save(to, quality=88)
        if not os.path.exists(to + ".import"):
            open(to + ".import", "w").write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\ncompress/mode=1\ncompress/lossy_quality=0.85\nmipmaps/generate=true\n')
        done += 1
    print("odvozeno", done)


if __name__ == "__main__":
    main()
