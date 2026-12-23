n=$1; D=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D/tmp/$n"
PROBE_TMP="$D/tmp/$n" RELEASE_SCRIPT="$D/mut/$n.sh" /bin/bash "$D/../logic/copy/scripts/release-test.sh" > "$D/log/$n.log" 2>&1
echo "$n: $(tail -1 "$D/log/$n.log") | $(grep '^  FAIL' "$D/log/$n.log" | head -2 | tr '\n' ';')"
