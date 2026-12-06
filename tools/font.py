"""Hand-drawn five-column outlines for IffyDOS text. Each pair is one scanline."""
from keymaps import PROFILES

UPPER = {
"A":"0e11111f111111","B":"1e11111e11111e","C":"0f10101010100f",
"D":"1e11111111111e","E":"1f10101e10101f","F":"1f10101e101010",
"G":"0e11101711110e","H":"1111111f111111","I":"0e04040404040e",
"J":"0702020202120c","K":"11121418141211","L":"1010101010101f",
"M":"111b1515111111","N":"11191915131311","O":"0e11111111110e",
"P":"1e11111e101010","Q":"0e11111115120d","R":"1e11111e141211",
"S":"0f10100e01011e","T":"1f040404040404","U":"1111111111110e",
"V":"111111110a0a04","W":"1111111515150a","X":"11110a040a1111",
"Y":"11110a04040404","Z":"1f01020408101f","0":"0e11131519110e",
"1":"040c040404040e","2":"0e11010204081f","3":"1e01010601011e",
"4":"02060a121f0202","5":"1f101e0101011e","6":"0608101e11110e",
"7":"1f010204080808","8":"0e11110e11110e","9":"0e11110f01020c",
"!":"04040404040004",'"':"0a0a0a00000000","#":"0a0a1f0a1f0a0a",
"$":"040f140e051e04","%":"19190204081313","&":"0c12140815120d",
"'":"04040800000000","(":"02040808080402",")":"08040202020408",
"*":"0004150e150400","+":"0004041f040400",",":"00000000000408",
"-":"0000001f000000",".":"00000000000004","/":"01010204081010",
":":"00000400000400",";":"00000400000408","<":"02040810080402",
"=":"00001f001f0000",">":"08040201020408","?":"0e110102040004",
"@":"0e11171517100e","[":"0e08080808080e","]":"0e02020202020e",
"£":"0609081c08081f","↑":"040e1504040404","←":"0008101f100800",
" ":"00000000000000",
}
LOWER = dict(zip("abcdefghijklmnopqrstuvwxyz",(
"00000e010f110f","1010161911111e","00000f1010100f","01010d1311110f",
"00000e111f100e","0609081c080808","00000f11110f010e","10101619111111",
"04000c0404040e","0200060202120c","10101214181412","0c04040404040e",
"00001a15151515","00001619111111","00000e1111110e","00001e11111e1010",
"00000f11110f0101","00001619101010","00000f100e011e","08081c08080906",
"0000111111130d","00001111110a04","0000111115150a","0000110a040a11",
"00001111110f010e","00001f0204081f")))
def glyph(c):
    if c == "ß":
        return bytes.fromhex("0c12121412121c")
    if c in "Ææ":
        return bytes.fromhex("0f14141e141417" if c=="Æ" else "00000e051f140f")
    if c in "Øø":
        return bytes.fromhex("0f13151519191e" if c=="Ø" else "00000f1315191e")
    import unicodedata
    decomposed = unicodedata.normalize("NFD",c)
    base = decomposed[0]
    if base in "Łł":
        return bytes.fromhex("1010121c18101f" if base=="Ł" else "0c04060c14040e")
    rows = bytes.fromhex(LOWER[base] if base in LOWER else UPPER.get(base,UPPER["?"]))
    if len(decomposed)==1:
        return rows.ljust(8,b"\0")
    mark=decomposed[1]
    if mark in ("\u0328","\u0327"):
        return rows[:7]+bytes([2 if mark=="\u0328" else 4])
    top={"\u0308":10,"\u030a":4,"\u0301":2,"\u0300":8,"\u0307":4}.get(mark,4)
    if mark=="\u030a":
        return bytes([4,10])+rows[-6:]
    return bytes([top])+rows[:7]

def charset(profile):
    national=PROFILES[profile][1]
    out=bytearray()
    for lower in (False,True):
        bank=[bytes(8) for _ in range(128)]
        def draw(i,c):
            bank[i]=bytes(v<<2 for v in glyph(c)).ljust(8,b"\0")
        for i,c in enumerate("@ABCDEFGHIJKLMNOPQRSTUVWXYZ[£]↑←"):
            draw(i,c.lower() if lower and c.isascii() and c.isalpha() else c)
        for i in range(32,64):
            draw(i,chr(i))
        # Useful line/shape symbols, all drawn from geometry, not a ROM font.
        for i in range(64,128):
            pattern=i-64
            bank[i]=bytes((0xf0 if pattern & (1 << (y//4*2)) else 0) |
                          (0x0f if pattern & (2 << (y//4*2)) else 0) for y in range(8))
        if lower:
            for i,c in enumerate("ABCDEFGHIJKLMNOPQRSTUVWXYZ",65): draw(i,c)
        for i,c in enumerate(national):
            draw(0x61+i,c)
            draw(0x71+i,c.lower())
        out.extend(b"".join(bank))
        out.extend(bytes(v^255 for bitmap in bank for v in bitmap))
    return bytes(out)
