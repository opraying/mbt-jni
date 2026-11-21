# Shared androidx inputs for gen-androidx.sh and pack-apk.sh (sourced).
# shellcheck shell=sh
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"

if [ -z "${JNI_ANDROIDX_DIRS:-}" ]; then
  _deps="$JNI_ROOT/../../mbt-platforms/deps"
  JNI_ANDROIDX_DIRS="$_deps/androidx:$_deps/androidx-transitive"
  unset _deps
fi
export JNI_ANDROIDX_DIRS

# Every class artifact (then every -sources.jar), one path per line, in
# JNI_ANDROIDX_DIRS order.
androidx_jar_list() {
  _old_ifs=$IFS
  IFS=:
  for _dir in $JNI_ANDROIDX_DIRS; do
    IFS=$_old_ifs
    if [ ! -d "$_dir" ]; then
      echo "androidx: missing directory $_dir (set JNI_ANDROIDX_DIRS)" >&2
      return 1
    fi
    _dir=$(CDPATH= cd -- "$_dir" && pwd)
    for _f in "$_dir"/*.aar "$_dir"/*.jar; do
      case "$_f" in
        *-sources.jar|*'*'*) ;;
        *) echo "$_f" ;;
      esac
    done
  done
  IFS=:
  for _dir in $JNI_ANDROIDX_DIRS; do
    IFS=$_old_ifs
    _dir=$(CDPATH= cd -- "$_dir" && pwd)
    for _f in "$_dir"/*-sources.jar; do
      [ -f "$_f" ] && echo "$_f"
    done
  done
  IFS=$_old_ifs
  unset _old_ifs _dir _f
}
