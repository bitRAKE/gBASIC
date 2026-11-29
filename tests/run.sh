#!/bin/bash
# run.sh [target ...] -- assemble every test for every target, compare with NAME.out
#	tests without .out (and NAME.in as input when present) are compared with x64
#	targets: x64 x86 c wasm		default: all of them
#	FASMG, CLANG, EDGE may point elsewhere
cd "$(dirname "$0")"
here=$(pwd -W)
FASMG=${FASMG:-/c/git/~tgrysztar/fasmg/core}
EDGE=${EDGE:-/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe}
export INCLUDE="$(cd .. && pwd -W);$(cd "$FASMG" && pwd -W)/examples/x86/include"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
targets=${*:-x64 x86 c wasm}
cp ../gbasic.h "$work"
bad=0; good=0

# the C projection is compiled and run by gcc under WSL
wslrun() { ( cd "$work" && MSYS_NO_PATHCONV=1 wsl -e "$@" ) }
wslpath_() { local p; p=$(cygpath -m "$1"); echo "/mnt/$(echo "${p:0:1}" | tr A-Z a-z)${p:2}"; }

build() {	# target source output
	"$FASMG/fasmg.exe" -e 4 -i "include 'basic-$1.g'" -i "include 'basic.g'" "$2" "$3" >"$work/log" 2>&1
}

execute() {	# target name input -> stdout, exit code
	case $1 in
	x64|x86)	timeout 20 "$work/$2.$1.exe" <"$3" ;;
	c)		wslrun gcc -O2 -w -o "$(wslpath_ "$work")/$2.c.bin" "$(wslpath_ "$work")/$2.c.c" -lm >&2 || return 99
			wslrun timeout 20 "$(wslpath_ "$work")/$2.c.bin" <"$3" ;;
	wasm)		python wasmrun.py "$EDGE" "$work/$2.wasm.wasm" "$3" ;;
	esac
}

for src in *.gbas; do
	name=${src%.gbas}
	in=/dev/null; [ -f "$name.in" ] && in="$name.in"
	for t in $targets; do
		case $t in x64|x86) ext=exe;; *) ext=$t;; esac
		if ! build $t "$src" "$(cygpath -m "$work")/$name.$t.$ext"; then
			echo "FAIL  $t  $name: does not assemble"; tail -n 4 "$work/log"; bad=$((bad+1)); continue
		fi
		execute $t "$name" "$in" 2>"$work/err" >"$work/raw"; rc=$?
		tr -d '' <"$work/raw" >"$work/got"
		[ $rc = 0 ] || echo "(exit code $rc)" >>"$work/got"
		if [ -f "$name.out" ]; then want="$name.out"
		else want="$work/$name.ref"; [ -f "$want" ] || cp "$work/got" "$want"; fi
		if diff -Z "$want" "$work/got" >"$work/diff"; then good=$((good+1))
		else echo "FAIL  $t  $name"; head -n 12 "$work/diff"; head -n 3 "$work/err"; bad=$((bad+1)); fi
	done
done
echo "$good passed, $bad failed"
[ $bad = 0 ]
