"""Original C64 keyboard translations, indexed by CIA1 switch row then column.

The wire positions are the published Commodore keyboard matrix. Regional
bindings are IffyDOS choices. National bytes are printable PETSCII graphics
positions paired with the original optional character generator.
"""
from pathlib import Path

PROFILES = {
    "standard": (("en-US", "en-GB"), ""),
    "fi-sv": (("fi-FI", "sv-SE"), "ÅÄÖØ"),
    "da": (("da-DK",), "ÅÆØ"),
    "no": (("nb-NO",), "ÅÆØ"),
    "de": (("de-DE",), "ÄÖÜß"),
    "pl": (("pl-PL",), "ĄĆĘŁŃÓŚŹŻ"),
    "fr": (("fr-FR",), "ÉÈÀÇÙ"),
}

MATRIX = [
    "DEL RETURN RIGHT F7 F1 F3 F5 DOWN",
    "3 W A 4 Z S E LSHIFT",
    "5 R D 6 C F T X",
    "7 Y G 8 B H U V",
    "9 I J 0 M K O N",
    "+ P L - . : @ ,",
    "POUND * ; HOME RSHIFT = UP /",
    "1 LEFT CTRL 2 SPACE CBM Q STOP",
]
KEYS = " ".join(MATRIX).split()
SPECIAL = dict(DEL=20, RETURN=13, RIGHT=29, F7=136, F1=133, F3=134,
               F5=135, DOWN=17, POUND=92, HOME=19, UP=94, LEFT=95,
               SPACE=32, STOP=3, CTRL=0, CBM=0, LSHIFT=0, RSHIFT=0)
SHIFT = {"1":"!", "2":'"', "3":"#", "4":"$", "5":"%", "6":"&",
         "7":"'", "8":"(", "9":")", "0":"0", ",":"<", ".":">",
         "/":"?", ":":"[", ";":"]", "=":"=", "-":221, "+":219,
         "DEL":148, "RIGHT":157, "DOWN":145, "HOME":147,
         "F1":137, "F3":138, "F5":139, "F7":140, "RETURN":141}

def tables(profile):
    letters = PROFILES[profile][1]
    normal = {k: SPECIAL[k] if k in SPECIAL else ord(k) for k in KEYS}
    shifted = {k: normal[k] + 128 if len(k) == 1 and k.isalpha()
               else normal[k] for k in KEYS}
    shifted.update({k: ord(v) if isinstance(v, str) else v for k,v in SHIFT.items()})
    alternate = dict.fromkeys(KEYS, 0)
    # Reserve C=+physical punctuation for the original symbols it displaces.
    for k in ("@", ":", ";", "=", "/", "*", "+", "-", ",", "."):
        alternate[k] = ord(k)

    def put(key, unshift, shift):
        normal[key], shifted[key] = unshift, shift

    def national(c):
        return 0xA1 + letters.index(c)

    def national_key(key,c):
        put(key,national(c),national(c) + 16)

    if profile in ("fi-sv", "da", "no", "de"):
        homes = {"fi-sv":"ÖÄÅ", "da":"ÆØÅ", "no":"ØÆÅ", "de":"ÖÄÜ"}[profile]
        for k,c in zip((":", ";", "@"), homes):
            national_key(k,c)
    if profile == "fi-sv":
        alternate[";"] = national("Ø")
        alternate["S"] = ord(";")
    if profile == "de":
        put("Y",ord("Z"),ord("Z")+128)
        put("Z",ord("Y"),ord("Y")+128)
        alternate["S"] = national("ß")
    if profile == "pl":
        for key,c in zip("ACELNOSXZ",letters):
            alternate[key] = national(c)
    if profile == "fr":
        for key,c in zip("AQZW;","QAWZM"):
            put(key,ord(c),ord(c)+128)
        put("M",ord(","),ord("?"))
        for k,c in zip("1234567890","&É\"'(-È_ÇÀ"):
            put(k,national(c) if c in letters else ord(c),ord(k))
        alternate["U"] = national("Ù")
        alternate["1"] = ord("!")
    return tuple(bytes(t[k] for k in KEYS) for t in (normal,shifted,alternate))

def write_include(profile, dest):
    sections = []
    for label,table in zip(("keys_plain","keys_shift","keys_cbm"),tables(profile)):
        sections.append(label + ":")
        for i in range(0,64,8):
            sections.append("    .byte " + ", ".join(f"${b:02x}" for b in table[i:i+8]))
    sections.extend(("keyboard_name:",f'    .byte "{profile.upper()}",0'))
    Path(dest).write_text("\n".join(sections)+"\n", encoding="ascii")
