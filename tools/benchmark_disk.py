"""Make the benchmark D64 from the Benchmark target exported by X64 IDE."""
import argparse
from pathlib import Path

from disk import fixture_payload, make_disk


ROOT = Path(__file__).resolve().parents[1]
LOAD_ADDRESS = 0x0801
BENCH_ADDRESS = 0x0c00
# 10 SYS2061, followed by BASIC's zero link. SYS enters the RTS at $080D.
BASIC_STUB = b"\x0b\x08\x0a\x00\x9e2061\x00\x00\x00\x60"


def benchmark_source():
    """Return the X64 Native source for a self-contained Benchmark target."""
    # Disk extraction only needs the exported PRG and disk layout.
    from expand_asm import expand
    from x64_native import sections

    groups = sections(expand(ROOT/"tests/bench.s", [], {}), "bench")
    code = groups.pop("CODE")
    definitions = groups.pop("definitions", [])
    groups.pop("HEADER", None)  # The IDE supplies the exported PRG header.
    if groups:
        raise ValueError(f"Unexpected benchmark segments: {', '.join(groups)}")
    stub = ", ".join(f"${byte:02x}" for byte in BASIC_STUB[:-1])
    return "\n".join([
        "; IffyDOS benchmark - X64 Native",
        "; Copyright Siteledger Solutions, 2026",
        "; Export this target as a PRG, then use tools/benchmark_disk.py.",
        "; LOAD\"BENCH\",8,1 then SYS3075 runs the 177-block timing test.",
        ".org $0801",
        f"    .byte {stub}",
        "start:",
        "    rts",
        *definitions,
        ".org $0c00",
        *code,
        "bench_end:",
        "",
    ])


def benchmark_prg(exported):
    """Remove the IDE target's BASIC stub and retain its $0C00 benchmark."""
    if len(exported) < 2 or int.from_bytes(exported[:2], "little") != LOAD_ADDRESS:
        raise ValueError("Export the Benchmark target as a PRG loaded at $0801")
    payload = exported[2:]
    if not payload.startswith(BASIC_STUB):
        raise ValueError("The PRG does not contain the Benchmark target's BASIC stub")
    offset = BENCH_ADDRESS-LOAD_ADDRESS
    program = payload[offset:]
    if not 6 <= len(program) <= 0x400 or program[0] != 0x4c or program[3] != 0x4c:
        raise ValueError("The PRG does not contain a valid benchmark at $0C00")
    end = BENCH_ADDRESS+len(program)
    if any(not BENCH_ADDRESS <= int.from_bytes(program[i:i+2], "little") < end
           for i in (1, 4)):
        raise ValueError("The benchmark entry points lie outside its code")
    return BENCH_ADDRESS.to_bytes(2, "little")+program


def benchmark_disk(exported):
    """Create the original deterministic 177-block disk layout."""
    program = benchmark_prg(exported)
    return make_disk([(b"BENCH177", b"\x00\x10"+fixture_payload(44956)),
                      (b"BENCH", program)],
                     title=b"IFFY BENCHMARK", interleave=10)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("program", nargs="?", type=Path, help="exported Benchmark PRG")
    parser.add_argument("--output", type=Path, default=ROOT/"dist/iffydos-benchmark.d64")
    parser.add_argument("--source", type=Path, help="write the native benchmark ASM source")
    args = parser.parse_args()
    if not args.program and not args.source:
        parser.error("provide an exported Benchmark PRG or --source")
    try:
        if args.source:
            source = benchmark_source()
            args.source.parent.mkdir(parents=True, exist_ok=True)
            args.source.write_text(source, encoding="utf-8")
            print(args.source)
        if args.program:
            data = benchmark_disk(args.program.read_bytes())
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_bytes(data)
            print(args.output)
    except (OSError, ValueError) as error:
        parser.exit(1, f"IffyDOS: {error}\n")
