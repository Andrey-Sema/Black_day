#include "shield_break_kernel.hpp"
#include <cassert>
#include <vector>
using namespace blackday::shield_break;
int main() {
	std::vector<double> w{ 50,0,30,-60,40,120,500, 50,136,30,76,40,120,500 };
	assert(first_pair(w,true,false,false,1,0,-200,true,16)==1);
	assert(first_pair(w,true,true,false,1,0,-200,true,16)==NONE);
	assert(first_pair(w,true,false,true,1,0,-200,true,16)==NONE);
	assert(first_pair(w,true,false,false,0,0,-200,true,16)==NONE);
	assert(first_pair(w,false,false,false,1,0,-200,true,16)==NONE);
	w[10]=76.5;
	assert(first_pair(w,true,false,false,1,0,-200,true,16)==NONE);
	w[10]=76;
	w[13]=0;
	assert(first_pair(w,true,false,false,1,0,-200,true,16)==NONE);
	w[13]=500;
	w[7]=-240;
	assert(first_pair(w,true,false,false,1,0,-200,true,16)==NONE);
	w[0]=-240; w[2]=-260; w[9]=-260;
	assert(first_pair(w,true,false,false,1,0,-200,true,16)==1);
	assert(first_pair(w,true,false,false,1,0,-200,false,16)==NONE);
	w[7]=-100; w[9]=-120;
	assert(first_pair(w,true,false,false,1,0,-200,true,16)==NONE);
	w[7]=-240; w[9]=-260; w[4]=64; w[11]=64;
	assert(first_pair(w,true,false,false,1,0,-200,true,16)==1);
	w.push_back(1);
	assert(first_pair(w,true,false,false,1,0,-200,true,16)==INVALID);
}
