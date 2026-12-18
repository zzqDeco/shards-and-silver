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


def simctl(command, *args, timeout=None):
    return sp.check_output(["xcrun", "simctl", command, os.environ["SIMULATOR_ID"], *args],
                           text=True, timeout=timeout).strip()


def relay_address(service, log):
    deadline = time.monotonic() + 10
    while service.poll() is None and time.monotonic() < deadline:
        with log.open("rb") as stream:
            line = stream.readline(128)
        if line.endswith(b"\n"):
            match = re.fullmatch(rb"Listening on (127\.0\.0\.1:\d+)\n", line)
            if match:
                return match[1].decode("ascii")
            break
        time.sleep(.05)
    raise RuntimeError(f"Relay failed to start, see {log}")


def stop(child):
    if child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=10)
        except sp.TimeoutExpired:
            child.kill()
            child.wait(timeout=10)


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
            if args.lan_east:
                flags += ("--lan-east",)
            if args.relay:
                flags += ("--relay",)
                if args.relay_loss:
                    flags += ("--relay-loss",)
                if args.second and name != "host":
                    flags += ("--second",)
            client_env = env.copy()
            if args.ranked:
                flags += ("--ranked",)
                url = os.environ["SHARDS_FIXTURES"].split(",")[len(clients)]
                if not re.fullmatch(r"ws://127\.0\.0\.1:\d+/shards/v1/play", url):
                    raise ValueError("Ranked replay requires isolated loopback accounts")
                client_env["SHARDS_ONLINE_URL"] = url
            clients[name] = sp.Popen([*cmd, *flags], stdout=log, stderr=sp.STDOUT, env=client_env)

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

    service = None
    env = dict(os.environ)
    env.pop("SHARDS_ONLINE_URL", None)
    try:
        if args.relay and not args.ranked:
            log = out / "relay.log"
            with log.open("wb") as stream:
                service = sp.Popen([ROOT / "build/relay", "-listen", "127.0.0.1:0"], stdout=stream)
            addr = relay_address(service, log)
            env["SHARDS_ONLINE_URL"] = f"ws://{addr}/shards/v1/play"
        marker = b"Online queued" if args.relay else b"LAN table="
        start("host", "--host", *(f"--{k}" for k in ("duo", "trio", "second", "rematch") if getattr(args, k)))
        wait_for("host", b"LAN East lobby seats=1 " if args.lan_east else marker, 70)
        if args.relay_loss:
            stop(service)
            wait_for("host", b"Online unavailable", 30)
        else:
            start("red", "--touch")
        if args.lan_east:
            # Force the host to spend time at both short-handed sizes.
            # Guests use the keypad, without receiving the host's game or map.
            for count, name in ((2, "blue"), (3, "gold")):
                wait_for("host", f"LAN East lobby seats={count} ".encode(), 70)
                start(name, "--touch")
        elif not args.duo and not args.relay_loss:
            wait_for("red", marker, 70)
            start("blue", "--touch", *([] if args.relay else ["--discover"]))
            if not args.trio:
                wait_for("blue", marker, 70)
                start("gold", "--touch", *([] if args.relay else ["--discover"]))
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
        cleanup_errors = []
        if phone in clients and clients[phone].poll() is None:
            try:
                simctl("terminate", BUNDLE, timeout=10)
                clients[phone].wait(timeout=10)
            except (OSError, sp.SubprocessError) as error:
                cleanup_errors.append(error)
        for child in [service, *clients.values()]:
            if child is not None:
                try:
                    stop(child)
                except (OSError, sp.SubprocessError) as error:
                    cleanup_errors.append(error)
    # Only report cleanup as the failure if the replay itself succeeded.
    if cleanup_errors:
        raise cleanup_errors[0]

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


def verify_lan_east(seats, logs):
    key = 2
    assert len(seats) == 4
    waiting = re.findall(r"^LAN East lobby seats=(\d+) map=(\d+)$", logs[0], re.M)
    assert waiting[:3] == [(str(n), str(key)) for n in (1, 2, 3)], waiting
    standings = set()
    discards = []
    for i, (seat, log) in enumerate(zip(seats, logs)):
        assert "Online queued" not in log and "Online table=" not in log
        assert "vkQueuePresentKHR=0" in log and "Journey complete" in log
        if i:
            assert "Retry after rejection on same keypad" in log
        else:
            assert (seat / "east-menu.png").is_file()
        for mark in ("east-deal", "east-mid", "east-next", "east-result", "23-floor"):
            assert (seat / f"{mark}.png").is_file(), (seat, mark)
        rounds = re.findall(rf"^Phase=4 seat={i} round=(\d+) ", log, re.M)
        assert list(dict.fromkeys(rounds)) == list("1234"), (seat, rounds)
        actions = re.findall(rf"^LAN East action seat={i} serial=(\d+) kind=(\w)$", log, re.M)
        played = [int(seq) for seq, kind in actions if kind == "D"]
        assert played and len(actions) == len({seq for seq, _ in actions}), (seat, actions)
        discards.extend(played)
        final = re.findall(rf"^LAN East final seat={i} map={key} serial=(\d+) scores=([-\d/]+)$", log, re.M)
        assert len(final) == 1, (seat, final)
        standings.add(final[0])
    assert len(standings) == 1, standings
    serial, points = standings.pop()
    assert len(discards) == len(set(discards)) and max(discards) < int(serial)
    scores = list(map(int, points.split("/")))
    assert len(scores) == 4 and sum(scores) == 100000, scores
    return (f"PASS LAN East map {key}, four seats, East 1–4, {len(discards)} discards, "
            f"final serial {serial}, scores {scores}")


def verify(seats, args):
    logs = [(seat / "play.log").read_text() for seat in seats]
    if args.lan_east:
        return verify_lan_east(seats, logs)
    host = logs[0]
    n = len(logs)
    tolerance = 1e-5
    mask = (1 << n) - 1
    assert "launch player=0 serial=0" in host, "host did not practice before admission"
    if args.relay_loss:
        assert "Online table=" not in host and "Journey complete" in host
        assert host.index("Online unavailable") < host.index("launch player=0 serial=0")
        return "PASS queue disconnected, practice continued, returned to bar"
    if args.relay:
        assert all("LAN table=" not in log and "LAN discovered" not in log for log in logs)
    else:
        assert "Retry after rejection on same keypad" in logs[1]
        if n >= 3:
            assert "LAN discovered table 001123456" in logs[2]
        assert f"LAN begin players={n} table={int(args.second)}" in host
    if args.ranked:
        rounds = re.findall(r"^LAN guest (round [123] shots=.*?) nearest=", host, re.M)
    else:
        assert host.count(f"LAN all seated mask={mask} placed={mask}") == 1 + int(args.rematch)
        rounds = re.findall(r"^round [123] shots=.*", host, re.M)
    assert len(rounds) == 3
    scores = [0] * 4
    total = 0
    for line in rounds:
        shots, awards, totals = (re.split(r"[,/]", part.split("=")[1]) for part in line.split()[2:])
        assert len(shots) == 4 and all(0 <= int(x) <= 3 for x in shots)
        assert all(x == "0" for x in shots[n:])
        total += sum(map(int, shots))
        assert len(awards) == 4
        for owner, amount in zip(map(int, awards), (1, 1, 3, 1)):
            assert -1 <= owner < n
            if owner >= 0:
                scores[owner] += amount
        assert scores == list(map(int, totals))
    serials = []
    for seat, log in enumerate(logs):
        prefix = "Online" if args.relay else "LAN"
        assert f"{prefix} table={int(args.second)} bodies=28 role={seat+1}" in log
        assert f"Cancelled seat={seat} serial={seat}" in log
        assert f"Escape cancelled seat={seat} serial={seat}" in log
        assert "vkQueuePresentKHR=0" in log and "Journey complete" in log
        assert "restarted=" + str(int(args.rematch)) in log
        assert log.count("Phase=2 ") == 1 and log.count("Phase=12 ") == 1 + int(args.rematch)
        assert log.count("Phase=11 ") == 1 and (seats[seat] / "23-floor.png").is_file()
        seats_at_setup = re.findall(r"^Phase=(?:3|12) .* placed=(\d+)", log, re.M)
        assert seats_at_setup == [str(mask)] * (2 + int(args.rematch))
        inputs = re.findall(rf"Input release seat={seat} serial=(\d+)", log)
        serials.extend(map(int, inputs))
        if args.ranked:
            assert "Profile ready=1 claimed=1 eligible=1" in log
            assert log.count("Ranked result before=") == 1
            assert "LAN all seated" not in log
            assert "LAN guest final=" + "/".join(map(str, scores)) + f" shots={total}" in log
            assert re.findall(r"^LAN guest (round [123] shots=.*?) nearest=", log, re.M) == rounds
            assert inputs == re.findall(r"LAN guest confirmed serial=(\d+)", log)
            continue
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
            "-f", "f32le", "-ar", "48000", "-ac", "2", "-i", seat / "mix.f32",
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
    for option in ("second", "duo", "trio", "rematch", "leave", "sim", "film"):
        parser.add_argument("--" + option, action="store_true")
    parser.add_argument("--ranked", action="store_true", help="Use the Go test harness and isolated accounts")
    parser.add_argument("--relay-loss", action="store_true", help="Stop the local relay during practice")
    parser.add_argument("--relay", action="store_true", help="Launch the local casual relay and four Mac clients")
    parser.add_argument("--lan-east", action="store_true",
                        help="Play LAN Riichi East with four Mac clients.")
    parser.add_argument("--bilingual", action="store_true",
                        help="Play with a Chinese Hawk and English Stag, Raven and Wolf")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--tour", choices=("en","zh"), help="Record the walk, hearth turn and local practice in stereo")
    opt = parser.parse_args()
    if opt.ranked and (opt.relay_loss or opt.rematch):
        parser.error("Ranked matches require a new admission each time")
    if opt.relay_loss or opt.ranked:
        opt.relay = True
    if opt.lan_east and opt.second:
        parser.error("--second selects a Crest map. Riichi East uses one table.")
    if opt.lan_east and (opt.relay or opt.duo or opt.trio or opt.sim or opt.tour or opt.rematch or opt.film):
        parser.error("--lan-east uses four local Mac clients and still captures")
    if opt.duo and opt.trio:
        parser.error("Choose either --duo or --trio")
    if opt.relay and (opt.duo or opt.trio or opt.sim or opt.tour):
        parser.error("--relay uses four Mac clients at the casual table")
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
