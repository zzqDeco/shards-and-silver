#!/usr/bin/env python3
"""Real SDL/Vulkan clients connected by TCP loopback. No game state injection."""
import argparse
import os
from pathlib import Path
import re
import subprocess as sp
import time

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "games.emberhall.shardsandsilver.demo"
MAC = ROOT / "build/macosx/Shards-test"
IOS = ROOT / "build/Xcode-iphonesimulator-tests/Build/Products/Release-iphonesimulator/Shards.app"


def simctl(command, *args):
    return sp.check_output(["xcrun", "simctl", command, os.environ["SIMULATOR_ID"], *args], text=True).strip()


def play(out, args):
    clients = {}
    phone = ("red" if args.duo else "blue") if args.sim else None
    if phone:
        simctl("install", IOS)

    def start(name, *flags):
        seat = out / name
        seat.mkdir()
        if args.bilingual:
            flags += ("-ShardsLanguage", "zh" if name == "red" else "en")
        if args.leave:
            flags += ("--leave",)
        if args.film:
            flags += ("--film",)
        if name == phone:
            cmd = ["xcrun", "simctl", "launch", "--console", os.environ["SIMULATOR_ID"], BUNDLE]
        else:
            cmd = [MAC, "--out", seat]
        with (seat / "play.log").open("wb") as log:
            clients[name] = sp.Popen([*cmd, *flags], stdout=log, stderr=sp.STDOUT)

    def wait_for(name, marker, timeout):
        deadline = time.monotonic() + timeout
        log = out / name / "play.log"
        while time.monotonic() < deadline:
            if marker in log.read_bytes():
                return
            if any(p.poll() not in (None, 0) for p in clients.values()):
                break
            time.sleep(.10)
        raise RuntimeError(f"{name} missing {marker!r}, see {log}")

    try:
        start("host", "--host", *(f"--{k}" for k in ("duo", "second", "rematch") if getattr(args, k)))
        wait_for("host", b"LAN table=", 70)
        start("red", "--touch")
        if not args.duo:
            wait_for("red", b"LAN table=", 70)
            start("blue", "--touch", "--discover")
        if phone:
            for marker, key in [(b"10-both.ppm", "arrival"), (b"11-seat.ppm", "turn")]:
                wait_for(phone, marker, 150)
                simctl("io", "screenshot", out / phone / (key + "-window.png"))
        for name in clients:
            wait_for(name, b"Presented ", 600)
        for name, child in clients.items():
            if name != phone and child.wait(timeout=10):
                raise RuntimeError(f"{name} failed")
    finally:
        if phone in clients and clients[phone].poll() is None:
            simctl("terminate", BUNDLE)
            clients[phone].wait(timeout=10)
        for child in clients.values():
            if child.poll() is None:
                child.terminate()
                child.wait(timeout=10)

    for name in clients:
        seat = out / name
        source = seat
        if name == phone:
            source = Path(simctl("get_app_container", BUNDLE, "data")) / "Library/Application Support/Ember/Shards/v5"
        log = (seat / "play.log").read_text()
        # The local output directory is new. During a film a still is copied
        # from its numbered frame, so only the frame number appears in the log.
        images = seat.glob("*.ppm")
        if name == phone:
            keys = set(re.findall(r"vkCmdCopyImageToBuffer ([\w-]+)\.ppm", log))
            images = [source / (k + ".ppm") for k in keys]
        for raw in images:
            key = raw.stem
            sp.run(["sips", "-s", "format", "png", raw, "--out", seat / (key + ".png")],
                   check=True, stdout=sp.DEVNULL)
            if name != phone:
                raw.unlink()
    return [out / name for name in clients]


def verify(seats, args):
    logs = [(seat / "play.log").read_text() for seat in seats]
    host = logs[0]
    n = len(logs)
    tolerance = 1e-5
    mask = (1 << n) - 1
    assert "launch player=0 serial=0" in host, "host did not practice before admission"
    assert "Retry after rejection on same keypad" in logs[1]
    if n==3:
        assert "LAN discovered table 001123456" in logs[2]
    assert f"LAN begin players={n} table={int(args.second)}" in host
    assert host.count(f"LAN all seated mask={mask} placed={mask}") == 1 + int(args.rematch)
    rounds = re.findall(r"^round [123] shots=.*", host, re.M)
    assert len(rounds) == 3
    scores = [0, 0, 0]
    total = 0
    for line in rounds:
        shots, awards, totals = (re.split(r"[,/]", part.split("=")[1]) for part in line.split()[2:])
        assert all(0 <= int(x) <= 3 for x in shots) and (n == 3 or shots[2] == "0")
        total += sum(map(int, shots))
        assert len(awards) == 4
        for owner, amount in zip(map(int, awards), (1, 1, 3, 1)):
            assert -1 <= owner < n
            if owner >= 0:
                scores[owner] += amount
        assert scores == list(map(int, totals))
    serials = []
    for seat, log in enumerate(logs):
        assert f"LAN table={int(args.second)} bodies=25 role={seat+1}" in log
        assert f"Cancelled seat={seat} serial={seat}" in log
        assert f"Escape cancelled seat={seat} serial={seat}" in log
        assert "vkQueuePresentKHR=0" in log and "Journey complete" in log
        assert "restarted=" + str(int(args.rematch)) in log
        assert log.count("Phase=2 ") == 1 and log.count("Phase=12 ") == 1 + int(args.rematch)
        assert log.count("Phase=11 ") == 1 and (seats[seat] / "23-bar.png").is_file()
        cups = re.findall(r"^cup landing .* positionError=(\S+)", log, re.M)
        assert cups and all(0 <= float(x) < tolerance for x in cups)
        inputs = re.findall(rf"Input release seat={seat} serial=(\d+)", log)
        serials.extend(map(int, inputs))
        if seat == 0:
            continue
        opening = re.findall(r"^LAN opening positionError=(\S+)", log, re.M)
        assert len(opening) == 1 + int(args.rematch)
        assert all(0 <= float(x) < tolerance for x in opening), (seat, opening)
        assert host.count(f"LAN guest cleared serial={seat} strike=0.0000,0.0000 role={seat+1}") == 2
        shot = rf" serial=(\d+) strike=(\S+) spin=(\S+) role={seat+1}"
        accepted = re.findall("LAN guest shot accepted" + shot, host)
        assert accepted == re.findall("LAN guest confirmed" + shot, log)
        assert inputs == [seq for seq, _, _ in accepted]
        assert any(abs(float(spin)) > .01 for _, _, spin in accepted)
        assert log.count("LAN guest round ") == 3
        for line in rounds:
            awards = line.split(" awards=")[1].split(" ")[0]
            assert "LAN guest " + line + " nearest=" + awards + " " in log
    assert sorted(serials) == list(range(total))
    return "\n".join([*rounds, f"PASS {n} clients, {total} unique launches, scores {scores}, rematch={args.rematch}"])


def encode(seat):
    sequence = seat / "sequence"
    frames = len((seat / "timeline.csv").read_text().splitlines()) - 1
    movie = seat / "gameplay.mp4"
    sp.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-framerate", "30", "-i", sequence / "%05d.ppm",
            "-f", "f32le", "-ar", "48000", "-ac", "1", "-i", seat / "mix.f32",
            "-pix_fmt", "yuv420p", "-preset", "veryfast", "-crf", "18", "-c:v", "libx264", "-c:a", "aac",
            "-movflags", "+faststart", movie], check=True)
    count = sp.check_output(["ffprobe", "-v", "error", "-count_frames", "-select_streams", "v:0",
                             "-show_entries", "stream=nb_read_frames", "-of", "csv=p=0", movie])
    if int(count) != frames:
        raise RuntimeError(f"{movie} expected {frames} decoded frames, got {count!r}")
    for i in range(frames):
        (sequence / f"{i:05}.ppm").unlink()
    sequence.rmdir()
    (seat / "mix.f32").unlink()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("second", "duo", "rematch", "leave", "sim", "film"):
        parser.add_argument("--" + option, action="store_true")
    parser.add_argument("--bilingual", action="store_true",
                        help="Play with a Chinese Hawk and English Stag and Raven")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--tour", choices=("en","zh"), help="Record the walk, hearth turn and local practice in stereo")
    opt = parser.parse_args()
    if opt.leave and not opt.rematch:
        parser.error("--leave exercises guest departure after --rematch")
    if opt.sim and opt.film:
        parser.error("Use --film on Mac and --sim for iPhone screenshots")
    folder = opt.out or ROOT / "captures/v5" / time.strftime("%Y%m%d-%H%M%S")
    folder.mkdir(parents=True)
    print(folder, flush=True)
    if opt.tour:
        sp.run([MAC, "--out", folder, "--tour", "--touch", "-ShardsLanguage", opt.tour], check=True)
        encode(folder)
        print(folder / "gameplay.mp4", flush=True)
        raise SystemExit
    seats = play(folder, opt)
    result = verify(seats, opt)
    print(result, flush=True)
    (folder / "verification.txt").write_text(result + "\n")
    if opt.film:
        for seat in seats:
            encode(seat)
