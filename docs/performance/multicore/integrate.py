"""Inject the experimental path into a separate native build and the disposable lab only."""
from pathlib import Path
src = Path("core/native/src")
code = Path("jobs.cpp").read_text().split("int main(")[0]
# The standalone file is the single source of arithmetic and pool logic.
(src/"lab_jobs.h").write_text("#pragma once\n" + code + r'''
#include <memory>
struct TestField {
    Work work;
    vector<Row> by_id;
    Frame f;
    unique_ptr<Pool> team;
    godot::PackedFloat64Array step(const godot::PackedFloat64Array &data, int64_t lanes, double radius) {
        // Controlled dense fixture only: no spawns, map changes, stat changes, elevation or water.
        // Combat can reset run_ticks, so this field must be read live on every pass.
        bool initial = !team;
        int stride = initial ? 18 : 8;
        if(lanes<1 || lanes>6 || data.size()%stride) return {};
        int n=int(data.size()/stride);
        if(initial) {
            by_id.resize(65536);
            team=make_unique<Pool>(int(lanes),work);
        }
        const double* p=data.ptr();
        f.input.resize(n);
        f.max_radius=radius;
        for(int i=0;i<n;++i,p+=stride) {
            if(!(p[0]>0 && p[0]<65536)) return {};
            auto& row=by_id[int(p[0])];
            if(initial) copy_n(p,18,row.begin());
            else {
                if(row[0]!=p[0]) return {};
                row[1]=p[1]; row[2]=p[2]; row[5]=p[3]; row[6]=p[4]; row[7]=p[5];
                row[10]=p[6]; row[11]=p[7];
            }
            f.input[i]=row;
        }
        work.prepare(f,true);
        team->run(0);
        godot::PackedFloat64Array output;
        output.resize(n*14);
        auto dst=output.ptrw();
        for(int i=0;i<n;++i,dst+=14) {
            auto fields=work.result[i].fields();
            copy_n(fields.begin(),14,dst);
            auto& row=by_id[int(f.input[i][0])];
            row[9]=fields[4];
            copy_n(fields.data()+8,6,row.data()+12);
        }
        return output;
    }
};
''')
p=src/"native_kernels.h"
s=p.read_text().replace('#include "range_worker.h"', '#include "range_worker.h"\n#include <memory>\nstruct TestField;')
s=s.replace("public:", """public:
    std::shared_ptr<::TestField> lab;
    godot::PackedFloat64Array lab_step(const godot::PackedFloat64Array &data, int64_t lanes, double radius);
""",1)
p.write_text(s)
p=src/"native_kernels.cpp"
s=p.read_text().replace("#include <algorithm>",'#include "lab_jobs.h"\n#include <algorithm>')
s=s.replace("void NativeKernels::_bind_methods() {",'''PackedFloat64Array NativeKernels::lab_step(const PackedFloat64Array &data, int64_t lanes, double radius) {
    if(!lab) lab=std::make_shared<::TestField>();
    return lab->step(data,lanes,radius);
}

void NativeKernels::_bind_methods() {
    ClassDB::bind_method(D_METHOD("lab_step","data","lanes","radius"), &NativeKernels::lab_step);''')
p.write_text(s)
