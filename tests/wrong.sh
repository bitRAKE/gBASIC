#!/bin/bash
# wrong.sh -- the programs of wrong.txt: errors that have to be reported, with their message
#	FASM2, PLAIN, FASMG as for run.sh
cd "$(dirname "$0")" || exit 1
FASM2=${FASM2:-$(dirname "$(command -v fasm2.cmd || command -v fasm2)")}
work=$(mktemp -d); trap 'rm -rf "${work:?}"' EXIT
home=$(cd .. && pwd -W)
if [ -n "$PLAIN" ]; then
	export INCLUDE="$home;$PLAIN"; front=("${FASMG:-$FASM2/fasmg.exe}" -i "include 'format/format.inc'")
else
	[ -f "$FASM2/include/fasm2.inc" ] || { echo "set FASM2 to the directory of fasm2"; exit 1; }
	export INCLUDE="$(cd "$FASM2" && pwd -W)/include;$home"; front=("$FASM2/fasmg.exe" "-iInclude('fasm2.inc')")
fi
awk -v d="$work" '/^=== / { n++; f = sprintf("%s/%02d.gbas", d, n); print substr($0, 5) > (d "/" sprintf("%02d", n) ".want"); next } n { print > f }' wrong.txt
good=0; bad=0
for f in "$work"/*.gbas; do
	want=$(cat "${f%.gbas}.want")
	timeout 100 "${front[@]}" -e9 -i "include 'basic/x64.g'" -i "include 'basic/basic.g'" "$(cygpath -m "$f")" "$(cygpath -m "${f%.gbas}.exe")" >"$work/log" 2>&1; rc=$?
	if [ "$want" = fine ] && [ $rc = 0 ]; then good=$((good+1))
	elif [ "$want" != fine ] && [ $rc != 0 ] && grep -qF "$want" "$work/log"; then good=$((good+1))
	else bad=$((bad+1)); echo "FAIL  $want"; cat "$f"; grep "rror" "$work/log" | head -n 3; fi
done
echo "wrong programs: $good passed, $bad failed"
[ $bad = 0 ]
