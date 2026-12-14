# Favicon: SLU:s symbol (ur slu-logotyp-vit.png, utan texten SLU) med en abborre (Artfaktas silhuett)
# under, vitt på Havsvik. Filerna hamnar i webb/public/ och följer med båda byggena (portalen och
# redigeringsverktyget). Kör om efter en ändring:
#
#   python3 webb/scripts/favicon.py webb webb/public
#
# Kräver Pillow (pip install pillow).
import json, re, sys
from PIL import Image, ImageDraw

webb = sys.argv[1]; ut = sys.argv[2]
TEMA = (0, 118, 129, 255)
logo = Image.open(f'{webb}/src/assets/slu-logotyp-vit.png').convert('RGBA')
symbol = logo.crop((106, 106, 319, 243))  # symbolen utan texten SLU
abborre = json.load(open(f'{webb}/src/assets/arter/silhuetter.json', encoding='utf-8'))['Abborre']
pts = [(float(x), float(y)) for x, y in re.findall(r'(-?[\d.]+)[ ,](-?[\d.]+)', abborre['d'])]

def rita(s, bredd_symbol=0.66, bredd_fisk=0.70, mellan=0.06, radie=0.18, skarpa=8):
    S = s * skarpa
    bild = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(bild)
    d.rounded_rectangle((0, 0, S - 1, S - 1), radius=int(radie * S), fill=TEMA)
    sw = int(bredd_symbol * S); sh = int(sw * symbol.height / symbol.width)
    fw = bredd_fisk * S; fh = fw * abborre['h'] / abborre['w']
    total = sh + mellan * S + fh
    y0 = (S - total) / 2
    sym = symbol.resize((sw, sh), Image.LANCZOS)
    bild.alpha_composite(sym, ((S - sw) // 2, int(y0)))
    fy = y0 + sh + mellan * S; fx = (S - fw) / 2
    k = fw / abborre['w']
    d.polygon([(fx + x * k, fy + y * k) for x, y in pts], fill=(255, 255, 255, 255))
    return bild.resize((s, s), Image.LANCZOS)

# Små storlekar: mindre marginal, så att symbolen och fisken syns i en flik.
def storlek(s):
    if s <= 16:
        return rita(s, bredd_symbol=0.80, bredd_fisk=0.88, mellan=0.03, radie=0.14)
    if s <= 48:
        return rita(s, bredd_symbol=0.74, bredd_fisk=0.80, mellan=0.05, radie=0.16)
    return rita(s)

if __name__ == '__main__':
    storlek(16).save(f'{ut}/favicon-16.png', optimize=True)
    storlek(32).save(f'{ut}/favicon-32.png', optimize=True)
    # iOS rundar själv hörnen och gör genomskinliga hörn svarta: hela rutan fylld.
    rita(180, radie=0).save(f'{ut}/apple-touch-icon.png', optimize=True)
    storlek(192).save(f'{ut}/ikon-192.png', optimize=True)
