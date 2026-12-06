"""Generate 1541 lookup data from the published four-bit to five-bit GCR code."""
CODES = (10, 11, 18, 19, 14, 15, 22, 23, 9, 25, 26, 27, 13, 29, 30, 21)


def tables(path):
    decoded = {a << 5 | b: hi << 4 | lo
               for hi, a in enumerate(CODES) for lo, b in enumerate(CODES)}
    lines = [".align 256"]
    def emit(name, values):
        lines.append(name + ":")
        for start in range(0, len(values), 16):
            lines.append("    .byte " + ",".join(values[start:start+16]))
    for name, pair in (("gcr_pairs", lambda page, i: page << 8 | i),
                       ("gcr_left", lambda page, i: i << 2 | page)):
        emit(name, [str(decoded.get(pair(p,i),0)) for p in range(4) for i in range(256)])
    for name, label, shift in (("gcr_page_a","gcr_left",6),("gcr_page_b","gcr_pairs",4),
                               ("gcr_page_c","gcr_pairs",2),("gcr_page_d","gcr_pairs",0)):
        emit(name,[f"(>{label})+{(i >> shift) & 3}" for i in range(256)])
    for name,shift in (("gcr_l4",4),("gcr_r4",-4),("gcr_l6",6),("gcr_r2",-2)):
        emit(name,[str((i << shift) & 255 if shift>0 else i >> -shift) for i in range(256)])
    path.write_text("\n".join(lines)+"\n",encoding="ascii")
