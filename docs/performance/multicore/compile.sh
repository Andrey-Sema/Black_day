set -eu
export PYTHONPATH="$PWD/buildsys"
export HOME="$PWD/home"
g++ -std=c++20 -pthread -Wall -Wextra -Werror -O3 -ffp-contract=off jobs.cpp -o jobs
cd core/native
python -m SCons -j2 platform=linux target=template_release > ../../compile.log 2>&1
