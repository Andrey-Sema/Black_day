#!/usr/bin/env bash
# Builds the native kernels (docs/CPP_MODULES.md) into bin/: debug and release libraries of the
# given platforms. Windows builds here with MinGW-w64 (cross-compiling from Linux); on Windows
# itself use native/build_windows.bat (Visual Studio). Set LLVM_MINGW_ROOT to use
# standalone LLVM-MinGW (UCRT) instead of GNU MinGW-w64 from Linux.
# Usage: tools/build_native.sh [linux] [windows] [android]     (default: linux windows)
#   needs: scons (pip install scons), g++; for windows: g++-mingw-w64-x86-64-posix
set -euo pipefail
cd "$(dirname "$0")/../native"
platforms=("$@")
[ ${#platforms[@]} -eq 0 ] && platforms=(linux windows)
[ -f godot-cpp/SConstruct ] || git submodule update --init godot-cpp
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"
verify_fresh=0
if [[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_REF:-} == refs/heads/build/abi47-msvc-portability-clean &&
		${GITHUB_WORKFLOW:-} == "Native libraries" ]]; then
	# Technical ref only: the product tree never contains this guard.
	[ "${#platforms[@]}" -eq 1 ] || { echo "expected only one clean native target" >&2; exit 1; }
	source ./ci_verify_fresh.sh
	verify_fresh=1
fi
for platform in "${platforms[@]}"; do
	if [ "$verify_fresh" -eq 1 ]; then fresh_prepare "$platform"; fi
	extra=()
	case "$platform" in
		linux) ;;
		windows)
			extra=(use_mingw=yes)
			if [ -n "${LLVM_MINGW_ROOT:-}" ]; then
				extra+=(use_llvm=yes use_static_cpp=no blackday_llvm_mingw=yes
					"mingw_prefix=$LLVM_MINGW_ROOT")
			fi
			;;
		android)
			extra=(arch=arm64 ndk_version=28.1.13356709)
			if [ -n "${ANDROID_NDK_ROOT:-}" ]; then
				extra+=(ANDROID_HOME=)
			fi
			;;
		*)
			echo "unknown platform: $platform (linux, windows, android)" >&2
			exit 2
			;;
	esac
	for target in template_debug template_release; do
		echo "== $platform $target"
		log="$(mktemp)"
		scons platform="$platform" target="$target" "${extra[@]}" verbose=yes -j"$JOBS" >"$log" 2>&1 || {
			tail -40 "$log"
			exit 1
		}
		# Determinism (docs/CPP_MODULES.md, section 4): no flag may allow FMA or fast math.
		if grep -Eq -- '-ffast-math|-Ofast|-funsafe-math-optimizations|-ffp-contract=(fast|on)' "$log"; then
			echo "forbidden floating-point flag in the build" >&2
			exit 1
		fi
		rm -f "$log"
	done
	if [ "$verify_fresh" -eq 1 ]; then fresh_check "$platform"; fi
done
ls -la ../bin
