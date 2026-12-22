#!/usr/bin/env bash
# Render one Blender animation on two computers. This one starts at the first frame, the helper at the last,
# and they stop where they meet.
#
#   ./meetrender.sh scene.blend 1 600 --helper me@laptop
#
#   --helper HOST          the other computer, as you would type it after ssh (key login, no password)
#   --helper-dir DIR       where the helper sees the folder of the .blend file, if the path is different there
#   --helper-blender PATH  Blender on the helper, if it is not simply "blender"
#   --chunk N              frames the helper takes at a time (default 30)
#
# Set BLENDER if Blender is not simply "blender" on this computer. Ends with 0 if every frame is there.
set -u
usage() { sed -n '2,/^set -u/{/^set -u/d;s/^# \{0,1\}//;p}' "$0"; exit 2; }
die() { echo "meetrender: $*" >&2; exit 2; }
say() { echo "[$(date +%T)] $*"; }

[ $# -ge 3 ] || usage
BLEND=$1 FIRST=$2 LAST=$3; shift 3
HELPER='' HELPER_DIR='' HELPER_BLENDER=blender CHUNK=30 BLENDER=${BLENDER:-blender}
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || usage
  case $1 in
    --helper) HELPER=$2 ;; --helper-dir) HELPER_DIR=$2 ;; --helper-blender) HELPER_BLENDER=$2 ;; --chunk) CHUNK=$2 ;;
    *) usage ;;
  esac; shift 2
done
for n in "$FIRST" "$LAST" "$CHUNK"; do [[ $n =~ ^[0-9]+$ ]] || die "not a frame number: $n"; done
[ "$FIRST" -le "$LAST" ] && [ "$CHUNK" -ge 1 ] || die "nothing to render"
[ -n "$HELPER" ] || usage
[ -f "$BLEND" ] || die "no such file: $BLEND"
DIR=$(cd "$(dirname "$BLEND")" && pwd) NAME=$(basename "$BLEND") LOG=$(mktemp -d)
HELPER_DIR=${HELPER_DIR:-$DIR}

# Each computer leaves an empty file when it starts a frame and skips frames that have a file already.
SHARE='import bpy; r=bpy.context.scene.render; r.use_placeholder=True; r.use_overwrite=False; bpy.context.scene.frame_step=1'
PATHS="import bpy
s=bpy.context.scene
print('MOVIE' if s.render.is_movie_format else 'IMAGES')
for f in range($FIRST, $LAST + 1): print('FRAME ' + bpy.path.abspath(s.render.frame_path(frame=f)))"
INFO=$("$BLENDER" -b "$DIR/$NAME" --python-expr "$PATHS" 2>/dev/null) || die "Blender could not open $BLEND"
grep -qx MOVIE <<<"$INFO" && die "the output is a video file. Set it to PNG or EXR, two computers cannot write one video"
mapfile -t FRAMES < <(sed -n 's/^FRAME //p' <<<"$INFO")
TOTAL=${#FRAMES[@]}; [ "$TOTAL" -eq $((LAST - FIRST + 1)) ] || die "could not read the output path"
path() { echo "${FRAMES[$(($1 - FIRST))]}"; }
finished() { local n=0 f; for f in "${FRAMES[@]}"; do [ -s "$f" ] && n=$((n + 1)); done; echo $n; }
drop_empty() { local f; for f in "${FRAMES[@]}"; do [ -f "$f" ] && [ ! -s "$f" ] && rm -f "$f"; done; }
# ServerAlive: without it, ssh waits for a helper that was switched off until the network gives up, which can take hours.
remote() { ssh -n -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 -o ServerAliveCountMax=4 "$HELPER" "$@"; }
here() { "$BLENDER" -b "$DIR/$NAME" --python-expr "$SHARE" -s "$FIRST" -e "$LAST" -a >>"$LOG/here.log" 2>&1; }

helper() {
  local hi=$LAST lo
  if ! remote "test -f $(printf %q "$HELPER_DIR/$NAME")" 2>/dev/null; then
    say "helper: cannot reach $HELPER, or it does not see $HELPER_DIR/$NAME. This computer renders alone"; return; fi
  while [ "$hi" -ge "$FIRST" ]; do
    if [ -n "${OLD[$hi]:-}" ]; then hi=$((hi - 1)); continue; fi      # from an earlier render
    lo=$((hi - CHUNK + 1)); [ "$lo" -lt "$FIRST" ] && lo=$FIRST
    if [ -e "$(path "$hi")" ]; then say "helper: frame $hi is taken, they have met"; return; fi
    say "helper: frames $lo to $hi"
    remote "$(printf '%q ' "$HELPER_BLENDER" -b "$HELPER_DIR/$NAME" --python-expr "$SHARE" -s "$lo" -e "$hi" -a)" >>"$LOG/helper.log" 2>&1 \
      || { say "helper: stopped, this computer finishes alone"; return; }
    if [ ! -e "$(path "$hi")" ]; then say "helper: its frames do not arrive here, this computer finishes alone"; return; fi
    hi=$((lo - 1))
  done
}

drop_empty                                  # left over from a render that was interrupted
declare -A OLD=(); for ((n = FIRST; n <= LAST; n++)); do [ -s "$(path $n)" ] && OLD[$n]=1; done
say "$TOTAL frames, $(finished) already there. Logs: $LOG"
trap 'kill 0' INT TERM
here & helper & wait
drop_empty
if [ "$(finished)" -lt "$TOTAL" ]; then say "filling $((TOTAL - $(finished))) gaps"; here; drop_empty; fi
say "$(finished) of $TOTAL frames are there"
[ "$(finished)" -eq "$TOTAL" ]
