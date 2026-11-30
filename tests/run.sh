#!/bin/bash
# run.sh [target ...] -- assemble every test for every target, compare with NAME.out
#	targets: x64 x86 c wasm		default: all of them
#	tests without .out are compared with the first target; NAME.in is the input
#
#	FASM2  directory of fasm2 (the launcher's own command line is used)
#	PLAIN  set it to test plain fasmg instead: a directory with format/format.inc,
#	       FASMG is then the executable
#	EDGE   a Chromium browser, for wasm; gcc under WSL is used for c
cd "$(dirname "$0")" || exit 1
FASM2=${FASM2:-$(dirname "$(command -v fasm2.cmd || command -v fasm2)")}
[ -f "$FASM2/include/fasm2.inc" ] || { echo "set FASM2 to the directory of fasm2"; exit 1; }
EDGE=${EDGE:-/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe}
work=$(mktemp -d); trap 'rm -rf "${work:?}"' EXIT
home=$(cd .. && pwd -W)
cp ../basic/gbasic.h "$work"
targets=${*:-x64 x86 c wasm}
bad=0; good=0

if [ -n "$PLAIN" ]; then
	export INCLUDE="$home;$PLAIN"
	front=("${FASMG:-$FASM2/fasmg.exe}" -i "include 'format/format.inc'")
else
	export INCLUDE="$(cd "$FASM2" && pwd -W)/include;$home"
	front=("$FASM2/fasmg.exe" "-iInclude('fasm2.inc')")
fi

build() {	# target source output
	timeout 100 "${front[@]}" -e4 -i "include 'basic/$1.g'" -i "include 'basic/basic.g'" "$2" "$3" >"$work/log" 2>&1
}

# the C projection is compiled and run by gcc under WSL
wslrun() { ( cd "$work" && MSYS_NO_PATHCONV=1 wsl -e "$@" ); }
wslname() { local p; p=$(cygpath -m "$1"); echo "/mnt/$(echo "${p:0:1}" | tr A-Z a-z)${p:2}"; }

execute() {	# target name input -> stdout, exit code
	case $1 in
	x64|x86)	timeout 20 "$work/$2.$1.exe" <"$3" ;;
	c)		wslrun gcc -O2 -w -o "$(wslname "$work")/$2.c.bin" "$(wslname "$work")/$2.c.c" -lm >&2 || return 99
			wslrun timeout 20 "$(wslname "$work")/$2.c.bin" <"$3" ;;
	wasm)		python wasmrun.py "$EDGE" "$work/$2.wasm.wasm" "$3" ;;
	esac
}

check() {	# target source name
	local t=$1 src=$2 name=$3 ext=$1 in=/dev/null want rc
	case $t in x64|x86) ext=exe;; esac
	[ -f "$name.in" ] && in=$name.in
	if ! build $t "$src" "$(cygpath -m "$work")/$name.$t.$ext"; then
		echo "FAIL  $t  $name: does not assemble"; tail -n 4 "$work/log"; return 1
	fi
	execute $t "$name" "$in" 2>"$work/err" >"$work/raw"; rc=$?
	tr -d '\015' <"$work/raw" >"$work/got"
	[ $rc = 0 ] || echo "(exit code $rc)" >>"$work/got"
	want=$name.out
	if [ ! -f "$want" ]; then
		want=$work/$name.ref
		[ -f "$want" ] || cp "$work/got" "$want"
	fi
	diff -Z "$want" "$work/got" >"$work/diff" && return 0
	echo "FAIL  $t  $name"; head -n 12 "$work/diff"; head -n 3 "$work/err"
	return 1
}

for src in *.gbas native/*.gbas; do
	[ -f "$src" ] || continue
	name=${src%.gbas}
	for t in $targets; do
		case $src:$t in native/*:c|native/*:wasm) continue;; esac	# programs with ASM blocks
		if [ "${src%%/*}" = native ]; then mkdir -p "$work/native"; fi
		if [ -n "$PLAIN" ] && grep -q "^; fasm2" "$src"; then continue; fi
		if check $t "$src" "$name"; then good=$((good+1)); else bad=$((bad+1)); fi
	done
done

python lint.py "$(cd "$FASM2" && pwd -W)/include" || bad=$((bad+1))
echo "$good passed, $bad failed"
[ $bad = 0 ]
