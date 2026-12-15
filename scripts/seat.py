#!/usr/bin/env python3
"""Drive one manual Shards-test seat through its input file and rendered frames."""

import argparse
import fcntl
from pathlib import Path
import re
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
POINTER = ("down", "move", "up", "click")
COMMANDS = ("start", "view", *POINTER, "overhead", "cancel", "fire", "keypad", "quit")


def commands(action, values):
    if action in POINTER:
        x, y = map(float, values)
        if not (0 <= x < 1280 and 0 <= y < 720):
            raise ValueError("坐标超出 1280 × 720 画面")
        return [f"{action} {x} {y}"]
    if action == "keypad":
        if len(values) != 1 or not re.fullmatch("[0-9]{9}", values[0]):
            raise ValueError("请在桌号输入页使用 keypad 加九位数字")
        keys = [10 if digit == "0" else int(digit) - 1 for digit in values[0]]
        keys.append(11)  # Join
        return [f"click {476 + k % 3 * 164} {320 + k // 3 * 74}" for k in keys]
    if values:
        raise ValueError(f"{action} 不接受额外参数")
    return ["view" if action == "start" else action]


def running(desk):
    # The child keeps this descriptor locked for its lifetime, including
    # shutdown. No PID file, inspection of game state or signal is needed.
    with (desk / "lifetime").open("a+") as lease:
        try:
            fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return True
        return False


def start(desk):
    if running(desk):
        raise RuntimeError("该座位已启动")
    (desk / "input").unlink(missing_ok=True)
    with (desk / "lifetime").open("a+") as lease, (desk / "errors.log").open("wb") as errors:
        fcntl.flock(lease, fcntl.LOCK_EX)
        subprocess.Popen(
            [ROOT / "build/macosx/Shards-test", "--desk", desk],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=errors,
            start_new_session=True, pass_fds=(lease.fileno(),),
        )


def send(desk, action):
    reply = desk / "view.ppm"
    reply.unlink(missing_ok=True)
    temp = desk / "pending.input"
    temp.write_text(action + "\n", encoding="ascii")
    temp.replace(desk / "input")
    deadline = time.monotonic() + 30
    while not reply.exists():
        if not running(desk):
            if action == "quit":
                (desk / "input").unlink(missing_ok=True)
                return
            raise RuntimeError(f"座位已退出，检查 {desk / 'errors.log'}")
        if time.monotonic() > deadline:
            raise TimeoutError(f"等待座位响应超时，检查 {desk / 'errors.log'}")
        time.sleep(.02)


def main():
    parser = argparse.ArgumentParser(
        description="手动操作隐藏座位。坐标按 1280×720 输入，在桌号页用 keypad 输入九位数字并加入。")
    parser.add_argument("seat")
    parser.add_argument("action", choices=COMMANDS)
    parser.add_argument("values", nargs="*", metavar="X Y 或桌号")
    args = parser.parse_args()
    if not re.fullmatch("[a-zA-Z0-9_-]+", args.seat):
        parser.error("座位名只允许英文字母、数字、下划线和连字符")
    try:
        actions = commands(args.action, args.values)
        desk = ROOT / "build/v4/desks" / args.seat
        desk.mkdir(parents=True, exist_ok=True)
        # The desk protocol has one outstanding request per seat.
        with (desk / "client").open("a+") as client:
            fcntl.flock(client, fcntl.LOCK_EX)
            if args.action == "start":
                start(desk)
            elif not running(desk):
                raise RuntimeError("座位未启动，请先运行 start")
            for action in actions:
                send(desk, action)
            if args.action == "quit":
                print(f"{args.seat} 已退出")
                return
            png = desk / "view.png"
            subprocess.run(["/usr/bin/sips", "-s", "format", "png", desk / "view.ppm", "--out", png],
                           stdout=subprocess.DEVNULL, check=True)
            print(png)
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{args.seat}  {error}\n")


if __name__ == "__main__":
    main()
