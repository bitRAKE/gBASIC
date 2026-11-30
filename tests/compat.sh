#!/bin/bash
# compat.sh -- gBASIC together with the headers that fasm2 programs use
cd "$(dirname "$0")" || exit 1
FASM2=${FASM2:-$(dirname "$(command -v fasm2.cmd || command -v fasm2)")}
[ -f "$FASM2/include/fasm2.inc" ] || { echo "set FASM2 to the directory of fasm2"; exit 1; }
export INCLUDE="$(cd "$FASM2" && pwd -W)/include;$(cd .. && pwd -W)"
work=$(mktemp -d); trap 'rm -rf "${work:?}"' EXIT
bad=0; good=0
try() {	# description, options ...
	local n=$1 out=$work/o.exe; shift
	rm -f "$out"
	if timeout 100 "$FASM2/fasmg.exe" "-iInclude('fasm2.inc')" "$@" -i "include 'basic/basic.g'" $src.gbas "$(cygpath -m "$out")" >"$work/log" 2>&1 &&
		"$out" | tr -d '\015' | diff -Zq - $src.out >/dev/null; then good=$((good+1))
	else echo "FAIL  $src, $n: $(grep -m1 rror "$work/log")"; bad=$((bad+1)); fi
}
for src in proc native/asm; do
	for t in x64 x86; do
		w=win${t#x}; w=${w/86/32}
		for h in ${w}a macro/proc${w#win} macro/struct macro/if macro/inline macro/resource macro/export macro/com${w#win} listing listing2 xcalm; do
			try "$h before $t" -i "include '$h.inc'" -i "include 'basic/$t.g'"
			case $h in listing*) ;; *) try "$h after $t" -i "include 'basic/$t.g'" -i "include '$h.inc'";; esac
		done
		for h in ${w}ax ${w}axp; do try "$h after $t" -i "include 'basic/$t.g'" -i "include '$h.inc'"; done
		try "FIX in use, $t" -i "LOADX fix mov" -i "include 'basic/$t.g'"
	done
done
echo "$good combinations work, $bad do not"
[ $bad = 0 ]
