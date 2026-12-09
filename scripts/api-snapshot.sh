#!/usr/bin/env bash
# API freeze helper (mbt-objc2 / mbt-win32 scripts/api-snapshot.sh analogue).
# Compares every package's public interface (`<Pkg>/pkg.generated.mbti`)
# against a saved baseline.
#
#   ./scripts/api-snapshot.sh save [DIR]   # copy current .mbti files to DIR
#   ./scripts/api-snapshot.sh diff [DIR]   # report removed (breaking) / added lines
#
# DIR defaults to ${API_BASELINE_DIR}, or the sibling mbt-platforms baseline when that tree is checked out next to this repo.
# Exit 1 when any line was removed or changed (a breaking change), 0 when only additions.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
DEFAULT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../mbt-platforms/api-baselines/jni/0.1.0" 2>/dev/null && pwd || echo .)" 
cmd="${1:-}"; dir="${2:-${API_BASELINE_DIR:-$DEFAULT_DIR}}"
pkgs() {
  for f in */pkg.generated.mbti; do
    [[ -f "$f" ]] || continue
    local p="${f%%/*}"
    case "$p" in
      JniTools|JniGen|JniHostGen|JniHarness) continue ;;
    esac
    echo "$p"
  done
}
case "$cmd" in
  save)
    rm -rf "$dir"; mkdir -p "$dir"
    n=0; for p in $(pkgs); do cp "$p/pkg.generated.mbti" "$dir/$p.mbti"; n=$((n + 1)); done
    git rev-parse HEAD > "$dir/REVISION" 2>/dev/null || true
    echo "saved $n package interfaces to $dir"
    ;;
  diff)
    [[ -d "$dir" ]] || { echo "no baseline at $dir (run: $0 save)" >&2; exit 2; }
    rm -f "$dir/.broke"
    for p in $(pkgs) $(cd "$dir" && ls *.mbti 2>/dev/null | sed 's/\.mbti$//'); do echo "$p"; done | sort -u |
    while read -r p; do
      old="$dir/$p.mbti"; new="$p/pkg.generated.mbti"
      if [[ ! -f "$new" ]]; then echo "REMOVED package $p"; echo 1 > "$dir/.broke"; continue; fi
      if [[ ! -f "$old" ]]; then echo "added package $p"; continue; fi
      rm_lines="$(comm -23 <(sort -u "$old") <(sort -u "$new") | grep -v '^\s*$' || true)"
      add_n="$(comm -13 <(sort -u "$old") <(sort -u "$new") | grep -vc '^\s*$' || true)"
      rm_n="$(printf '%s' "$rm_lines" | grep -c . || true)"
      if [[ "$rm_n" != 0 ]]; then
        echo "BREAKING $p: -$rm_n +$add_n"; printf '%s\n' "$rm_lines" | head -20 | sed 's/^/  - /'
        echo 1 > "$dir/.broke"
      elif [[ "$add_n" != 0 ]]; then
        echo "additive $p: +$add_n"
      fi
    done
    if [[ -f "$dir/.broke" ]]; then rm -f "$dir/.broke"; exit 1; fi
    echo "no breaking API changes"
    ;;
  *) echo "usage: $0 save|diff [DIR]" >&2; exit 2 ;;
esac
