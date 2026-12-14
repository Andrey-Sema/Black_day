#!/bin/bash
set -euo pipefail
export PATH="$PWD/sdk/bin:$PATH"
export PYTHONPATH="$PWD/sdk"
cd c/native
scons platform=linux target=template_release verbose=yes -j4 > ../../results/build.log 2>&1 || { tail -14 ../../results/build.log |cut -c1-340;exit 1; }
if grep -Eq -- '-ffast-math|-Ofast|-funsafe-math-optimizations|-ffp-contract=(fast|on)' ../../results/build.log;then echo invalid-flags;exit 1;fi
sha256sum ../bin/libblackday.linux.template_release.x86_64.so
