#!/bin/sh
# Fail when the Java that goes into every APK uses an API above minSdk.
#   check-min-sdk.sh [--min N]   (default $ANDROID_MIN_API, else 26: the APK minSdkVersion)
# Scans the bytecode of JniRuntime/java (MbtHandler), the JniHostGen classes
# (MbtActivity, MbtAdapter, MbtBench) and every [subclass] stub
# (generated/stubs/*.stub) against the platform's data/api-versions.xml, the
# table Android lint's NewApi check uses. A class or member added after
# minSdk (SequencedCollection.addLast is API 35) is an error: d8 --min-api
# does not reject it, and the APK fails with NoClassDefFoundError /
# NoSuchMethodError on older devices. Needs JNI_ANDROID_ENV (JDK,
# android.jar); without it only a source denylist over JniRuntime/java runs.
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
MIN="${ANDROID_MIN_API:-26}"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --min) MIN="$2"; shift 2 ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "check-min-sdk: unknown arg '$1'" >&2; exit 1 ;;
  esac
done
cd "$ROOT"

# 1. Source denylist (no SDK needed): "API regex" pairs, applied when API > MIN.
# Comment lines are ignored.
BAD=""
while read -r api pattern; do
  [ -n "$api" ] || continue
  [ "$api" -gt "$MIN" ] || continue
  hits=$(find JniRuntime/java -name '*.java' -exec grep -nHE "$pattern" {} + \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(\*|//)' || true)
  if [ -n "$hits" ]; then
    BAD="$BAD$hits (API $api)
"
  fi
done <<'DENY'
30 (List|Set|Map)\.(of|copyOf|ofEntries)\(
33 java\.lang\.ref\.Cleaner|Cleaner\.create|java\.lang\.invoke\.VarHandle
34 \.toList\(\)|Character\.toString\([a-z]+\)
35 SequencedCollection|SequencedMap|\.(addFirst|addLast|getFirst|getLast|removeFirst|removeLast|reversed)\(
DENY
if [ -n "$BAD" ]; then
  echo "check-min-sdk: API above minSdk $MIN in runtime Java sources:" >&2
  printf '%s' "$BAD" >&2
  exit 1
fi

if [ -z "${JNI_ANDROID_ENV:-}" ] || [ ! -f "${JNI_ANDROID_ENV:-}" ]; then
  echo "check-min-sdk: source denylist ok; bytecode check skipped (JNI_ANDROID_ENV unset)"
  exit 0
fi
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"
API_XML="$ANDROID_HOME/platforms/android-$ANDROID_API/data/api-versions.xml"
if [ ! -f "$API_XML" ]; then
  echo "check-min-sdk: missing $API_XML" >&2
  exit 1
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/jni-minsdk.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/classes" "$WORK/host/stubs"
# shellcheck disable=SC2046
"$JAVA_HOME/bin/javac" --release 17 -nowarn -classpath "$ANDROID_JAR" -d "$WORK/classes" \
  $(find JniRuntime/java -name '*.java')
STUBS=$(ls generated/stubs/*.stub 2>/dev/null | tr '\n' ' ' || true)
env -u MOON_CC -u MOON_AR -u JNI_TARGET \
  JNI_HOST_DIR="$WORK/host" JNI_LIB_NAME=check JNI_STUB_LOAD_LIB=1 JNI_STUBS="$STUBS" \
  moon run --target native JniHostGen >/dev/null
# shellcheck disable=SC2046
"$JAVA_HOME/bin/javap" -v -p $(find "$WORK/classes" "$WORK/host" -name '*.class') > "$WORK/javap.txt"

python3 - "$API_XML" "$MIN" "$WORK/javap.txt" <<'PY'
import re, sys
import xml.etree.ElementTree as ET

api_xml, min_api, javap = sys.argv[1], int(sys.argv[2]), sys.argv[3]
classes = {}
for _, el in ET.iterparse(api_xml):
    if el.tag != "class":
        continue
    since = int(el.get("since", "1"))
    members = {}
    supers = []
    for child in el:
        if child.tag in ("method", "field"):
            members[child.get("name")] = int(child.get("since", since))
        elif child.tag in ("extends", "implements"):
            supers.append(child.get("name"))
    classes[el.get("name")] = (since, members, supers)
    el.clear()

def member_since(owner, key, seen):
    if owner in seen or owner not in classes:
        return None
    seen.add(owner)
    _, members, supers = classes[owner]
    if key in members:
        return members[key]
    for sup in supers:
        found = member_since(sup, key, seen)
        if found is not None:
            return found
    return None

ref = re.compile(r'=\s+(Class|Methodref|InterfaceMethodref|Fieldref)\s+\S+\s+//\s+(.*)$')
bad = set()
current = "?"
eff_min = min_api
checked = 0
for line in open(javap, encoding="utf-8", errors="replace"):
    if line.startswith("Classfile "):
        current = re.sub(r"^.*/jni-minsdk\.[^/]+/", "", line.split()[1])
        eff_min = min_api
        # Post-minSdk [subclass] stubs (mbt/sub/<owner>.class) are guarded by
        # @JniRuntime.require_api(<owner.since>) before FindClass/new, so their
        # effective floor is max(min_api, owner.since).
        m_sub = re.match(r"^host/stubs/mbt[./]sub[./](.+)\.class$", current)
        if m_sub:
            sub_owner = m_sub.group(1).replace(".", "/")
            if sub_owner in classes:
                eff_min = max(min_api, classes[sub_owner][0])
        continue
    m = ref.search(line)
    if not m:
        continue
    kind, text = m.group(1), m.group(2).strip().replace('"', "")
    if kind == "Class":
        owner = text.lstrip("[")
        if owner.startswith("L") and owner.endswith(";"):
            owner = owner[1:-1]
        if owner not in classes:
            continue
        checked += 1
        since = classes[owner][0]
        if since > eff_min:
            bad.add("%s: class %s (API %d > %d)" % (current, owner, since, eff_min))
        continue
    owner, _, rest = text.partition(".")
    name, _, desc = rest.partition(":")
    if owner not in classes:
        continue
    checked += 1
    key = name + desc if kind != "Fieldref" else name
    since = max(classes[owner][0], member_since(owner, key, set()) or 0)
    if since > eff_min:
        bad.add("%s: %s %s.%s (API %d > %d)" % (current, kind, owner, key, since, eff_min))
if bad:
    print("check-min-sdk: APIs above minSdk %d:" % min_api, file=sys.stderr)
    for b in sorted(bad):
        print("  " + b, file=sys.stderr)
    sys.exit(1)
print("check-min-sdk: ok, %d platform references at or below API %d" % (checked, min_api))
PY
