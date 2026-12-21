# Temporary hosted-build guard; sourced from tools/build_native.sh in native/.
fresh_fail() { printf 'clean native artifact: %s\n' "$*" >&2; exit 1; }
fresh_all=(
	../bin/libblackday.linux.template_debug.x86_64.so
	../bin/libblackday.linux.template_release.x86_64.so
	../bin/libblackday.windows.template_debug.x86_64.dll
	../bin/libblackday.windows.template_release.x86_64.dll
	../bin/libblackday.android.template_debug.arm64.so
	../bin/libblackday.android.template_release.arm64.so
)
fresh_prepare() {
	local source=36b79ba530f4f86dff1712e9344a32d3f7440d8b head parent pin filed tracked
	[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_REPOSITORY:-} == Andrey-Sema/Black_day ]] || fresh_fail 'not the intended GitHub runner'
	[[ ${GITHUB_REF:-} == refs/heads/build/abi47-msvc-portability-clean && ${GITHUB_WORKFLOW:-} == "Native libraries" ]] || fresh_fail 'wrong build ref'
	head=$(git rev-parse HEAD)
	parent=$(git cat-file commit HEAD | awk 'BEGIN { h=1 } /^$/ { h=0 } h && $1=="parent" { print $2 }')
	[[ $head == "${GITHUB_SHA:?}" && $parent == "$source" && $source =~ ^[0-9a-f]{40}$ ]] || fresh_fail 'wrong workflow or source commit'
	pin=$(git -C .. ls-tree HEAD -- native/godot-cpp | awk '$1=="160000" && $2=="commit" {print $3}')
	[[ $pin == c83a65144f01ad65b4fbbca76f1a4108d2fca1f2 ]] || fresh_fail 'wrong godot-cpp gitlink'
	[[ -f godot-cpp/SConstruct && $(git -C godot-cpp rev-parse HEAD) == "$pin" ]] || fresh_fail 'submodule missing or mismatched'
	git -C .. diff --quiet HEAD -- || fresh_fail 'dirty source checkout'
	grep -F 'const VERSION: int = 47' ../src/sim/siege/siege_session.gd >/dev/null || fresh_fail 'wrong GDS owner ABI'
	grep -F 'h[0] != 47' src/native_siege_session.cpp >/dev/null || fresh_fail 'wrong native packet ABI'
	grep -F 'int64_t owner_version() const { return 47; }' src/native_siege_session.h >/dev/null || fresh_fail 'wrong native owner ABI'
	git -C godot-cpp diff --quiet HEAD -- || fresh_fail 'dirty submodule'
	tracked=$(git -C .. ls-files -- ':(glob)bin/libblackday.*' | LC_ALL=C sort)
	[[ $tracked == "$(printf '%s\n' "${fresh_all[@]#../}" | LC_ALL=C sort)" ]] || fresh_fail 'unexpected tracked library list'
	case "$1" in
		linux) fresh_pair=("${fresh_all[@]:0:2}") ;;
		windows) fresh_pair=("${fresh_all[@]:2:2}") ;;
		android) fresh_pair=("${fresh_all[@]:4:2}") ;;
		*) fresh_fail 'unexpected platform' ;;
	esac
	rm -f -- "${fresh_all[@]}"
	filed=$(find ../bin -maxdepth 1 -name 'libblackday.*' -print)
	[[ -z $filed ]] || fresh_fail 'a stale/unexpected library remains'
	printf 'source=%s workflow=%s godot_cpp=%s run=%s attempt=%s platform=%s\n' \
		"$source" "$head" "$pin" "${GITHUB_RUN_ID:?}" "${GITHUB_RUN_ATTEMPT:?}" "$1"
}
fresh_check() {
	local p files
	files=$(find ../bin -maxdepth 1 -name 'libblackday.*' -print | LC_ALL=C sort)
	[[ $files == "$(printf '%s\n' "${fresh_pair[@]}" | LC_ALL=C sort)" ]] || fresh_fail 'wrong output names or count'
	for p in "${fresh_pair[@]}"; do
		[[ -f $p && ! -L $p && -s $p ]] || fresh_fail "not a fresh regular library: $p"
	done
	case "$1" in
		linux)
			bash ../tools/check_native_glibc.sh
			for p in "${fresh_pair[@]}"; do
				readelf -hW "$p" | grep -E 'Machine:.*X86-64' >/dev/null
				readelf --dyn-syms -W "$p" | grep -E 'GLOBAL.*DEFAULT.*black_day_library_init$' >/dev/null
			done ;;
		windows)
			for p in "${fresh_pair[@]}"; do
				"${LLVM_MINGW_ROOT:?}/bin/llvm-readobj" --file-headers "$p" | grep -F 'IMAGE_FILE_MACHINE_AMD64' >/dev/null
				"${LLVM_MINGW_ROOT:?}/bin/llvm-readobj" --coff-exports "$p" | grep -E '^[[:space:]]*Name: black_day_library_init$' >/dev/null
			done ;;
		android) bash ../tools/check_android_native.sh ;;
	esac
	sha256sum -- "${fresh_pair[@]}"
}
