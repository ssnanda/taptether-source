# shellcheck shell=bash
# Shared helpers for bin/ commands and ./release.sh. Source it; never run it.
#   source "$(dirname "$0")/lib/common.sh"

TT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TT_REPO='ssnanda/taptether-source'
TT_PUBLIC_REPO='ssnanda/taptether.com'

# Colours only on a terminal.
if [[ -t 1 ]]; then
  B=$'\033[1m' D=$'\033[2m' R=$'\033[31m' G=$'\033[32m' Y=$'\033[33m' C=$'\033[36m' N=$'\033[0m'
else
  B='' D='' R='' G='' Y='' C='' N=''
fi

say() { printf '\n%s▶ %s%s\n' "$B$C" "$*" "$N"; }
ok() { printf '%s✓%s %s\n' "$G" "$N" "$*"; }
warn() { printf '%sWARNING:%s %s\n' "$Y" "$N" "$*" >&2; }
die() { printf '%sERROR:%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is required${2:+ ($2)}."; }

# ask QUESTION → true on Enter/yes. Running a command is the decision; prompts only confirm.
ask() { local reply; printf '%s [Y/n] ' "$1"; read -r reply; [[ ! "$reply" =~ ^[Nn]([Oo])?$ ]]; }

# Print the script's header comment (lines 2.. up to the first non-comment line) as help.
usage() { awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; }
help_if_asked() { case "${1:-}" in -h|--help) usage; exit 0 ;; esac; }

tt_version() { tr -d '[:space:]' < "$TT_ROOT/VERSION"; }

# Pushing or publishing only from main of the canonical source repository.
require_main() {
  [[ "$(git -C "$TT_ROOT" branch --show-current)" == main ]] || die 'Switch to the main branch first.'
  case "$(git -C "$TT_ROOT" remote get-url origin 2>/dev/null || true)" in
    "git@github.com:$TT_REPO.git"|"ssh://git@github.com/$TT_REPO.git"|"https://github.com/$TT_REPO.git"|"https://github.com/$TT_REPO") ;;
    *) die "origin is not $TT_REPO." ;;
  esac
}

# Bump A.B.C+N in FILE by KIND (patch|minor|major); prints the new version.
bump_file() {
  python3 - "$1" "${2:-patch}" <<'PY'
import re, sys
from pathlib import Path
path, kind = Path(sys.argv[1]), sys.argv[2]
m = re.fullmatch(r'(\d+)\.(\d+)\.(\d+)\+(\d+)', path.read_text().strip())
if not m: raise SystemExit(f'Unexpected version format in {path}')
a, b, c, n = map(int, m.groups())
if kind == 'major': a, b, c = a + 1, 0, 0
elif kind == 'minor': b, c = b + 1, 0
elif kind == 'patch': c += 1
else: raise SystemExit('Kind must be patch, minor or major')
new = f'{a}.{b}.{c}+{n + 1}'
path.write_text(new + '\n')
print(new)
PY
}

# box COLOUR TITLE LINE… → a rounded rectangle sized to the longest line.
box() {
  local colour="$1" title="$2" width=0 line bar; shift 2
  for line in "$title" "$@"; do (( ${#line} > width )) && width=${#line}; done
  bar="$(printf '%*s' $((width + 2)) '' | sed 's/ /─/g')"
  printf '\n%s╭%s╮%s\n' "$colour" "$bar" "$N"
  printf '%s│%s %s%s%s%*s %s│%s\n' "$colour" "$N" "$B$colour" "$title" "$N" $((width - ${#title})) '' "$colour" "$N"
  printf '%s├%s┤%s\n' "$colour" "$bar" "$N"
  for line in "$@"; do printf '%s│%s %s%*s %s│%s\n' "$colour" "$N" "$line" $((width - ${#line})) '' "$colour" "$N"; done
  printf '%s╰%s╯%s\n\n' "$colour" "$bar" "$N"
}
