"""A pretend Blender writes small files, and a pretend ssh runs the helper's commands on this computer."""
import os
import subprocess
from pathlib import Path

import pytest

SCRIPT = Path(__file__).parents[1] / "meetrender.sh"

BLENDER = """#!/usr/bin/env python3
import os, pathlib, sys, time
args, out = sys.argv, pathlib.Path(sys.argv[2]).parent / "frames"
out.mkdir(exist_ok=True)
if "-a" not in args:
    code = args[args.index("--python-expr") + 1]
    first, last = eval("(" + code.split("range(")[1].split(" + 1)")[0] + ")")
    print(os.environ.get("KIND", "IMAGES"))
    for n in range(first, last + 1):
        print(f"FRAME {out}/f_{n:04}.png")
    sys.exit()
who = os.environ.get("WHO", "here")
for n in range(int(args[args.index("-s") + 1]), int(args[args.index("-e") + 1]) + 1):
    frame = out / f"f_{n:04}.png"
    try:
        frame.touch(exist_ok=False)
    except FileExistsError:
        continue
    if who == "helper" and str(n) == os.environ.get("LOST_AT"):
        sys.exit(255)                       # the empty file stays behind, like after a power cut
    time.sleep(0.03)
    frame.write_text(who)
"""

SSH = """#!/usr/bin/env bash
echo "$*" >>"$SSH_LOG"
[ -z "${HELPER_OFF:-}" ] || exit 255
while [ "$1" != me@laptop ]; do shift; done; shift
WHO=helper bash -c "$*"
"""


@pytest.fixture
def render(tmp_path):
    tools = tmp_path / "bin"
    tools.mkdir()
    for name, text in (("blender", BLENDER), ("ssh", SSH)):
        (tools / name).write_text(text)
        (tools / name).chmod(0o755)
    scene = tmp_path / "my scene"
    scene.mkdir()
    (scene / "a.blend").touch()

    def run(last=20, **env):
        p = subprocess.run([SCRIPT, scene / "a.blend", "1", str(last), "--helper", "me@laptop", "--chunk", "4"], text=True, capture_output=True,
                           timeout=60, env={**os.environ, "PATH": f"{tools}:{os.environ['PATH']}", "SSH_LOG": str(tmp_path / "ssh.log"), **env})
        p.frames = [f.read_text() for f in sorted((scene / "frames").glob("*.png"))]
        return p
    run.log, run.frames = tmp_path / "ssh.log", scene / "frames"
    return run


def test_both_render_and_every_frame_is_there(render):
    p = render()
    assert p.returncode == 0 and len(p.frames) == 20 and set(p.frames) == {"here", "helper"}
    assert p.frames[0] == "here" and p.frames[-1] == "helper"


def test_helper_is_off(render):
    p = render(HELPER_OFF="1")
    assert p.returncode == 0 and p.frames == ["here"] * 20 and "renders alone" in p.stdout


def test_helper_is_lost_in_the_middle_of_a_chunk(render):
    p = render(LOST_AT="18")
    assert p.returncode == 0 and len(p.frames) == 20 and "" not in p.frames
    assert p.frames[16] == "helper" and p.frames[17] == "here" and "finishes alone" in p.stdout


def test_a_silent_helper_is_noticed(render):
    render()
    for line in render.log.read_text().splitlines():
        assert "ServerAliveInterval=5" in line and "ServerAliveCountMax=4" in line


def test_finished_frames_stay_and_gaps_are_filled(render):
    render.frames.mkdir()
    (render.frames / "f_0020.png").write_text("old")
    (render.frames / "f_0003.png").touch()
    p = render()
    assert p.returncode == 0 and p.frames[19] == "old" and p.frames[2] in ("here", "helper")


def test_a_video_file_is_refused(render):
    p = render(KIND="MOVIE")
    assert p.returncode == 2 and "video file" in p.stderr
