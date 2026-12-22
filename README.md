# meet-in-the-middle-render

You have two computers and one Blender animation. Normally you would split the frames by hand, guess wrong, and one computer ends up waiting for the other.

Here one computer starts at the first frame and the other at the last. They work towards each other and stop where they meet. The faster one simply does more.

    $ ./meetrender.sh scene.blend 1 60 --helper me@laptop --chunk 8
    [23:31:30] 60 frames, 0 already there. Logs: /tmp/tmp.Rj83Psoiq3
    [23:31:31] helper: frames 53 to 60
    [23:31:36] helper: frames 45 to 52
    [23:31:40] helper: frames 37 to 44
    [23:31:45] helper: frames 29 to 36
    [23:31:48] helper: frame 28 is taken, they have met
    [23:31:48] 60 of 60 frames are there

It is one bash script. There is no server to install and nothing runs in the background.

## What you need

- Linux or macOS with bash 4 or newer (macOS comes with 3.2, so use the one from Homebrew)
- the same Blender version on both computers
- a folder both can write to, for example over NFS, SMB or SSHFS, with the .blend file and its textures in it
- `ssh` to the helper with a key, without typing a password
- image output (PNG, EXR). Two computers cannot write one video file

Save the output path in the .blend file relative to it (`//frames/shot_`), so it fits both computers.

## Options

| | |
|---|---|
| `--helper HOST` | the other computer, as you would type it after `ssh` |
| `--helper-dir DIR` | where the helper sees the folder, if the path is different there |
| `--helper-blender PATH` | Blender on the helper, if it is not simply `blender` |
| `--chunk N` | frames the helper takes at a time, default 30 |

Blender starts again for every chunk. If your scene takes long to open, use a bigger chunk. If single frames take long, use a smaller one.

## If something goes wrong

- **The helper disappears:** this computer notices after about 25 seconds and finishes alone.
- **You stop it or the power goes out:** run the same command again. Frames that are finished stay, gaps are filled.
- **You changed the scene:** delete the old frames first, because finished frames are never rendered again.

After stopping with Ctrl+C, the helper may still finish the chunk it is working on.

Tested with Blender 5.3 on two Linux computers. The macOS version is untested. Tests: `pip install pytest`, then `pytest`. They use a pretend Blender and a pretend helper.

Idea and testing: Bence Gregus. The code was written with Claude Code. MIT licence.
