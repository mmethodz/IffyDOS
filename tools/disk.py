"""Create the original, deterministic 35-track disk used by the ROM tests."""
from math import ceil

SECTORS = [0] + [21]*17 + [19]*7 + [18]*6 + [17]*5


def address(track, sector):
    if not (1 <= track <= 35 and 0 <= sector < SECTORS[track]):
        raise ValueError(f"invalid track/sector {track}/{sector}")
    return (sum(SECTORS[:track]) + sector) * 256


def fixture_payload(length=16384):
    return bytes(((i * 73 + (i >> 7) + 19) & 255) for i in range(length))


def make_disk(files, title=b"IFFYDOS TEST", interleave=3):
    if len(files) > 8:
        raise ValueError("fixture generator supports one directory sector")
    disk = bytearray(sum(SECTORS)*256)
    def block(tr, se):
        start = address(tr, se)
        return memoryview(disk)[start:start+256]
    used = {(18, 0), (18, 1)}
    # Start near the directory on a freshly inserted disk. Interleave sectors.
    free = [(t, s) for t in (list(range(17, 0, -1)) + list(range(19, 36)))
            for phase in range(interleave) for s in range(phase, SECTORS[t], interleave)]
    directory = block(18, 1)
    directory[:2] = b"\x00\xff"
    for index, (name, data) in enumerate(files):
        if not (1 <= len(name) <= 16 and data):
            raise ValueError("a fixture needs a 1..16 byte name and nonempty data")
        chunks = ceil(len(data)/254)
        chain, free = free[:chunks], free[chunks:]
        if len(chain) != chunks:
            raise ValueError("disk is full")
        for i, key in enumerate(chain):
            sector = block(*key)
            chunk = data[i*254:(i+1)*254]
            successor = chain[i+1] if i+1 < chunks else (0,len(chunk)+1)
            sector[:2] = bytes(successor)
            sector[2:2+len(chunk)] = chunk
            used.add(key)
        entry = directory[index*32:(index+1)*32]
        entry[2:5] = bytes((0x82, *chain[0]))
        entry[5:21] = name.ljust(16, b"\xa0")
        entry[30:32] = chunks.to_bytes(2, "little")
    bam = block(18, 0)
    bam[:4] = bytes((18, 1, 0x41, 0))
    for tr in range(1,36):
        mask = sum(1 << s for s in range(SECTORS[tr]) if (tr,s) not in used)
        bam[4*tr:4*tr+4] = bytes([mask.bit_count()])+mask.to_bytes(3, "little")
    bam[0x90:0xab] = (title.ljust(16,b"\xa0") + b"\xa0\xa0IF\xa02A\xa0\xa0\xa0\xa0")[:27]
    return bytes(disk)


def fixtures(wedge, bench, boot):
    return make_disk([
        (b"HELLO", b"\x00\xc8\xa9\x07\x8d\x20\xd0\x60"),
        (b"IFFYTEST", b"\x00\x20" + fixture_payload()),
        (b"IFFYDOS", wedge),
        (b"IFFYBOOT", boot),
        (b"SINGLE", b"\x00\x20\x5a"),
        (b"BENCH", bench),
        (b"EMPTYPRG", b"\x00\x20"),
        (b"\xa1\xa2\xa3", b"\x00\x20\x41"),
    ])
