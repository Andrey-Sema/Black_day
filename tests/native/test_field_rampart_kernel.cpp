#include "field_rampart_kernel.hpp"

#include <array>
#include <cassert>
#include <vector>

int main() {
	using namespace blackday::field_rampart;
	using Row = std::array<double, OUTPUT>;
	const std::vector<double> input{
		3, 1180, 200, 1160, 140, 40, 120, 0,
		7, -400, 300, -432, 240, 64, 120, 0,
		8, 200, 750, 140, 718, 120, 64, 1,
		10, 800, 600, 740, 580, 120, 40, 1
	};
	std::vector<Row> found;
	const auto emit = [&](int64_t id, double lo, double hi, double nx, double ny) {
		found.push_back({double(id),lo,hi,nx,ny});
	};
	assert(modules(input, 800, 600, emit));
	assert(found.size() == 8);
	assert((found[0] == Row{100006,140,200,1,0}));
	assert((found[1] == Row{100007,200,260,1,0}));
	assert((found[2] == Row{100014,240,300,-1,0}));
	assert((found[4] == Row{100016,140,200,0,1}));
	assert((found[6] == Row{100020,740,800,0,1}));
	auto bad = input;
	bad[INPUT] = 3;
	assert(!modules(bad, 800, 600, emit) && found.size() == 8);
	bad = input;
	bad.back() = 3;
	assert(!modules(bad, 800, 600, emit) && found.size() == 8);
}
