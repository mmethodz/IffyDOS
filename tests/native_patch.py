"""Cold-boot the checkbox profiles in X64 IDE's native VICE on a disposable disk."""
import argparse
from contextlib import contextmanager
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading

from native import ROOT, Resident
from patch_roms import select_roms
from prompt_cases import check_display, check_prompt, check_reset, display_disk, prompt_disk


@contextmanager
def session(vice, data, work, choice, ntsc, disk=None, stock_drive=False, second_disk=None):
    args = [str(vice.resolve()), "-no-redirect-streams", "-default", "-sounddev", "web", "-warp",
            "-directory", str(data.resolve()), "-logfile", str(work/"vice.log"),
            "-model", "ntsc" if ntsc else "pal", "-drive8type", "1542", "-drive8truedrive",
            "+trapdevice8", *choice["viceArguments"]]
    if disk:
        args.extend(["-8", str(disk)])
    if second_disk:
        args.extend(["-drive9type", "1542", "-drive9truedrive", "+trapdevice9", "-9", str(second_disk)])
    env = dict(os.environ, X64_NATIVE_PIPE="1", APPDATA=str(work), XDG_CONFIG_HOME=str(work))
    with subprocess.Popen(args, cwd=work, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)) as proc:
        timer = threading.Timer(150, proc.kill)
        timer.start()
        try:
            c64 = Resident(proc)
            c64.call(3)
            if choice["mode"] == "standard":
                c64.until(lambda: "READY." in c64.screen())
                assert "COMMODORE 64 BASIC V2" in c64.screen() and "IFFYDOS" not in c64.screen()
            elif stock_drive:
                c64.until(lambda: "BASIC BYTES FREE" in c64.screen() and c64.screen().rstrip(" @").endswith("READY."), 50)
            else:
                c64.until(lambda: "IFFYDOS PEER" in c64.screen() and c64.screen().rstrip(" @").endswith("READY."), 50)
                assert "**** COMMODORE 64 BASIC V2 ****" in c64.screen()
                assert "64K RAM SYSTEM  38911 BASIC BYTES FREE" in c64.screen()
            yield c64
            c64.call(15)        # close the emulator and flush the scratch disk
        finally:
            timer.cancel()
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)


def exercise(vice, data, kit, ntsc=False, stock_drive=False, standard=False, reactivate=False,
             no_disk=False, prompt=False, display=False, reset=False):
    with tempfile.TemporaryDirectory(prefix="iffydos-patch-test-") as tmp:
        work = Path(tmp)
        cache = work/"user-cache"
        disk = work/"scratch.d64"
        second_disk = None
        if prompt:
            disk.write_bytes(prompt_disk())
            second_disk = work/"second.d64"
            second_disk.write_bytes(prompt_disk(b"SECOND DRIVE"))
        elif display:
            disk.write_bytes(display_disk())
        elif reset:
            disk.write_bytes(prompt_disk())
        else:
            shutil.copyfile(ROOT/"dist/iffydos-benchmark.d64", disk)
        stock = select_roms("standard", data)
        if standard:
            with session(vice, data, work, stock, ntsc, disk) as c64:
                c64.run('LOAD"BENCH",8,1')
                assert c64.ram(0xc00, 1) == b"\x4c" and not cache.exists()
            return {"standardProfile": "passed"}
        active = select_roms("enable", data, cache, kit)
        if display:
            active["viceArguments"].extend(["+VICIIdsize", "-VICIIfilter", "0"])
            with session(vice, data, work, active, ntsc, disk) as c64:
                result = check_display(c64)
            with session(vice, data, work, active, ntsc, disk) as c64:
                result.update(check_display(c64, interrupt=True))
            return result
        if stock_drive:
            args = active["viceArguments"]
            args[args.index("-dos1541II")+1] = stock["resources"]["DosName1541ii"]
        with session(vice, data, work, active, ntsc, None if no_disk else disk, stock_drive, second_disk) as c64:
            if stock_drive:
                assert "IFFYDOS PEER" not in c64.screen()
                c64.run('LOAD"BENCH",8,1')
                assert c64.ram(0xc00, 1) == b"\x4c"
                return {"stockDriveFallback": "passed"}
            assert "IFFYDOS PEER" in c64.screen()
            assert 0xc000 <= int.from_bytes(c64.ram(0x330, 2), "little") < 0xce00
            if no_disk:
                return {"pairedWithoutDisk": "passed"}
            if prompt:
                return check_prompt(c64)
            if reset:
                return check_reset(c64)
            c64.run('LOAD"BENCH",8,1')
            c64.run("SYS3075", 75)
            record = c64.ram(0xf00, 9)
            assert record[4:7] == (0x1000+44956).to_bytes(2, "little")+b"\x00", record
            assert record[8] == 0 and c64.ram(0xcf2a, 1)[0] == 177
            retries = int.from_bytes(c64.ram(0xcf7e, 2), "little")
            cycles = int.from_bytes(record[:4], "little")
        result = {"standard": "NTSC" if ntsc else "PAL", "bytes": 44956, "verifiedFrames": 177,
                  "frameRetries": retries, "cycles": cycles, "seconds": cycles/(1022730 if ntsc else 985248)}
        if reactivate:
            with session(vice, data, work, select_roms("standard", data), ntsc, disk) as c64:
                c64.type('10 PRINT"PATCH TEST OK"')
                c64.run('SAVE"ROUNDTRIP",8')
                c64.run("NEW")
                c64.run('LOAD"ROUNDTRIP",8')
                assert "PATCH TEST OK" in c64.run("RUN").split("RUN")[-1]
                c64.run('VERIFY"ROUNDTRIP",8')
            again = select_roms("enable", data, cache, kit)
            assert again == active
            with session(vice, data, work, again, ntsc, disk) as c64:
                assert "IFFYDOS PEER" in c64.screen()
                c64.run('LOAD"ROUNDTRIP",8')
                assert c64.ram(0xcf2a, 1) == b"\x01"
                assert "PATCH TEST OK" in c64.run("RUN").split("RUN")[-1]
            result["stockSaveReloadRunVerifyAndPatchedReload"] = "passed"
        return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("vice", "data", "kit"):
        parser.add_argument(arg, type=Path)
    parser.add_argument("--ntsc", action="store_true")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--reactivate", action="store_true", help="test enabled, stock and enabled on the same disk")
    mode.add_argument("--stock-drive", action="store_true")
    mode.add_argument("--standard", action="store_true")
    mode.add_argument("--no-disk", action="store_true")
    mode.add_argument("--prompt", action="store_true", help="test BASIC shortcuts, function keys and boot colors")
    mode.add_argument("--display", action="store_true", help="test actual video on LOAD, error and RUN/STOP")
    mode.add_argument("--reset", action="store_true", help="exercise commands after CPU, power and C64-only resets")
    print(json.dumps(exercise(**vars(parser.parse_args()))))
