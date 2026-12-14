"""Standalone scheduler probe for a disposable, single-process benchmark."""
from pathlib import Path
src=Path("core/native/src")
p=src/"native_kernels.h"
s=p.read_text().replace("    std::shared_ptr<::TestField> lab;", """    godot::PackedInt64Array lab_sample(int64_t cpu);
    std::shared_ptr<::TestField> lab;""")
p.write_text(s)
p=src/"native_kernels.cpp"
s=p.read_text().replace('void NativeKernels::_bind_methods() {','''void NativeKernels::_bind_methods() {
    ClassDB::bind_method(D_METHOD("lab_sample","cpu"), &NativeKernels::lab_sample);''')
p.write_text(s)
(src/"lab_scheduler.cpp").write_text(r'''
#include "native_kernels.h"
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <sys/syscall.h>
#include <sched.h>
#include <unistd.h>
#include <fcntl.h>
#include <cstdio>
#endif
// cpu >= 0: save and pin this thread, -1: observe, -2: restore
godot::PackedInt64Array blackday::NativeKernels::lab_sample(int64_t cpu) {
    godot::PackedInt64Array a;
    a.resize(6);
    int64_t* r=a.ptrw();
    r[2]=0; r[3]=-1; r[4]=-1; r[5]=0;
#ifdef _WIN32
    static thread_local DWORD_PTR mask=0;
    if(cpu>=0) {
        if(cpu>=64 || mask) r[2]=1;
        else {
            mask=SetThreadAffinityMask(GetCurrentThread(),DWORD_PTR(1)<<cpu);
            if(!mask) r[2]=1;
        }
    } else if(cpu==-2 && mask) {
        if(!SetThreadAffinityMask(GetCurrentThread(),mask)) r[2]=1;
        mask=0;
    }
    r[0]=GetCurrentThreadId();
    r[1]=GetCurrentProcessorNumber();
    LARGE_INTEGER q;
    QueryPerformanceCounter(&q);
    r[5]=q.QuadPart;
#else
    static thread_local cpu_set_t mask;
    static thread_local bool saved=false;
    if(cpu>=0) {
        if(cpu>=CPU_SETSIZE || saved || sched_getaffinity(0,sizeof mask,&mask) || !CPU_ISSET(cpu,&mask)) r[2]=1;
        else {
            cpu_set_t one; CPU_ZERO(&one); CPU_SET(cpu,&one);
            if(sched_setaffinity(0,sizeof one,&one)) r[2]=1;
            else saved=true;
        }
    } else if(cpu==-2 && saved) {
        if(sched_setaffinity(0,sizeof mask,&mask)) r[2]=1;
        saved=false;
    }
    r[0]=syscall(SYS_gettid);
    r[1]=sched_getcpu();
    struct Counter {
        int fd=open("/proc/thread-self/schedstat",O_RDONLY|O_CLOEXEC);
        ~Counter(){ if(fd>=0) close(fd); }
    };
    static thread_local Counter c;
    char buf[160];
    ssize_t n=pread(c.fd,buf,sizeof(buf)-1,0);
    if(n>0) {
        buf[n]=0;
        unsigned long long run,wait;
        if(sscanf(buf,"%llu %llu",&run,&wait)==2) {
            r[3]=static_cast<int64_t>(run);
            r[4]=static_cast<int64_t>(wait);
        }
    }
#endif
    return a;
}
''')
p = Path("lab/src/core/sim_runner.gd")
s = p.read_text().replace("func _run() -> void:", """var test_probe: Object
var test_cpu := -1
var test_start := PackedInt64Array()
var test_end := PackedInt64Array()
var test_error := 0
var test_stamp := 0

func _run() -> void:
	if test_probe != null:
		test_stamp = Time.get_ticks_usec()
		test_start = test_probe.call(&"lab_sample", test_cpu)""")
s=s.replace("\n\nfunc _record_phase(",'''
	if test_probe != null:
		test_end = test_probe.call(&"lab_sample", -1)
		test_error = test_start[2] + test_end[2]
		if test_cpu >= 0:
			var restored: PackedInt64Array = test_probe.call(&"lab_sample", -2)
			test_error += restored[2]


func _record_phase(''')
p.write_text(s)
p=Path("lab/tools/profile_performance_matrix.gd")
s=p.read_text().replace("func _initialize() -> void:",'''func _initialize() -> void:
	if OS.get_environment("LAB_SCHED") == "1":
		start_probe.call_deferred()
		return''')
p.write_text(s + "\n"+Path("probe.gd.txt").read_text())
