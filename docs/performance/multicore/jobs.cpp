// Standalone replay of the dense-field arithmetic from Black Day c412546.
// Only synthetic recordings produced by trace.py. No live SimWorld, renderer or GDExtension.
// Build: g++ -std=c++20 -O3 -ffp-contract=off -pthread jobs.cpp -o jobs
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <mutex>
#include <numeric>
#include <stdexcept>
#include <thread>
#include <vector>
using namespace std;
using Clock = chrono::steady_clock;

struct V {
    float x, y;
    V operator+(V o) const { return {x+o.x,y+o.y}; }
    V operator-(V o) const { return {x-o.x,y-o.y}; }
    V operator*(float k) const { return {x*k,y*k}; }
    float sq() const { return x*x + y*y; }
};
struct State {
    V p, v;
    int still, run;
    V pushed, carry, later, last;
    array<double,14> fields() const {
        return {p.x,p.y,v.x,v.y,double(still),double(run),pushed.x,pushed.y,
                carry.x,carry.y,later.x,later.y,last.x,last.y};
    }
};
using Row = array<double,18>;
struct BodyInput {
    vector<V> pos, prev, carry, later, last;
    vector<double> radius, z, speed;
    vector<int> id, flags, still, run, engaged;
    void pack(const vector<Row>& rows) {
        int n=int(rows.size());
        pos.resize(n); prev.resize(n); carry.resize(n); later.resize(n); last.resize(n);
        radius.resize(n); z.resize(n); speed.resize(n);
        id.resize(n); flags.resize(n); still.resize(n); run.resize(n); engaged.resize(n);
        for(int i=0;i<n;i++) {
            auto& r=rows[i];
            auto vec=[&](int j) { return V{float(r[j]),float(r[j+1])}; };
            id[i]=int(r[0]); pos[i]=vec(1); radius[i]=r[3]; z[i]=r[4]; flags[i]=int(r[5]);
            prev[i]=vec(6); speed[i]=r[8]; still[i]=int(r[9]); run[i]=int(r[10]);
            engaged[i]=int(r[11]); carry[i]=vec(12); later[i]=vec(14); last[i]=vec(16);
        }
    }
};
struct Frame {
    double max_radius;
    vector<Row> input;
    vector<array<double,14>> expected;
    BodyInput ready;
};
vector<Frame> load(const char* filename) {
    ifstream in(filename,ios::binary);
    if(!in) throw runtime_error("Missing capture");
    vector<Frame> out;
    while(in.peek()!=EOF) {
        double h[2];
        if(!in.read((char*)h,sizeof h) || !(h[0]>=1 && h[0]<=10000 && h[1]>0 && h[1]<1000))
            throw runtime_error("Bad header");
        auto& f=out.emplace_back();
        f.max_radius=h[1];
        f.input.resize(size_t(h[0])); f.expected.resize(f.input.size());
        if(!in.read((char*)f.input.data(),sizeof(Row)*f.input.size()) ||
           !in.read((char*)f.expected.data(),sizeof(f.expected[0])*f.input.size()))
            throw runtime_error("Short capture");
        f.ready.pack(f.input);
    }
    if(out.size()!=40) throw runtime_error("Expected 40 frames");
    return out;
}

// Scratch spatial index built once by the owner per snapshot, including stable scatter.
struct Grid {
    vector<int> start, item, cell;
    int x0=0,y0=0,w=0,h=0;
    static int at(double x) {return int(floor(x/64.0));}
    void build(const BodyInput& a) {
        int n=int(a.id.size()), xmax=-100000, ymax=xmax;
        x0=y0=100000;
        for(V p:a.pos) {
            x0=min(x0,at(p.x)); y0=min(y0,at(p.y));
            xmax=max(xmax,at(p.x)); ymax=max(ymax,at(p.y));
        }
        w=xmax-x0+1; h=ymax-y0+1;
        start.assign(w*h+1,0); cell.resize(n); item.resize(n);
        for(int i=0;i<n;++i) {
            cell[i]=-1;
            if((a.flags[i]&9)!=1) continue;
            V p=a.pos[i];
            cell[i]=(at(p.y)-y0)*w+at(p.x)-x0;
            ++start[cell[i]];
        }
        partial_sum(start.begin(),start.end(),start.begin());
        for(int i=n-1;i>=0;i--) if(cell[i]>=0) item[--start[cell[i]]]=i;
    }

    // The eight lowest IDs among eligible neighbours, in ID order.
    V separation(const BodyInput& a,int i,double rmax) const {
        if((a.flags[i]&11)!=3) return {};
        V p=a.pos[i], push{};
        double r=a.radius[i], reach=r+rmax-1.5;
        int left=max(0,at(p.x-reach)-x0), right=min(w-1,at(p.x+reach)-x0);
        int top=max(0,at(p.y-reach)-y0), bottom=min(h-1,at(p.y+reach)-y0);
        int best[8], count=0;
        for(int y=top;y<=bottom;y++) for(int x=left;x<=right;x++) {
            int c=y*w+x;
            for(int k=start[c];k<start[c+1];k++) {
                int j=item[k];
                if(i==j || a.z[i]!=a.z[j] || (count==8 && a.id[j]>=a.id[best[7]])) continue;
                double d2=(p-a.pos[j]).sq(), threshold=r+a.radius[j]-1.5;
                if(d2>=reach*reach || d2>=threshold*threshold) continue;
                int atIndex=min(count,7);
                while(atIndex>0 && a.id[best[atIndex-1]]>a.id[j]) {
                    best[atIndex]=best[atIndex-1]; --atIndex;
                }
                best[atIndex]=j;
                if(count<8) ++count;
            }
        }
        for(int k=0;k<count;++k) {
            int j=best[k];
            V away=p-a.pos[j];
            double d=sqrt(double(away.sq()));
            if(d>0.001) away={away.x/float(d),away.y/float(d)};
            else away={a.id[i]>a.id[j]?1.0f:-1.0f,0.0f};
            push=push+(away*float(r+a.radius[j]-1.5-d))*((a.flags[j]&4)?1.0f:0.5f);
        }
        return push;
    }
};

struct Work {
    Grid grid;
    BodyInput scratch;
    vector<State> result;
    vector<V> pushes;
    const BodyInput* in=nullptr;
    int n=0, stage=0;
    double radius=0;
    alignas(64) atomic<int> next{0};
    int block=128;

    void prepare(const Frame& f,bool packed) {
        if(packed) scratch.pack(f.input);
        in=packed ? &scratch : &f.ready;
        radius=f.max_radius; n=int(in->id.size());
        grid.build(*in); result.resize(n); pushes.resize(n);
    }
    void apply(int i,V push) {
        auto& a=*in; auto& b=result[i];
        b.last=push*0.25f;
        b.carry=a.later[i]+b.last; b.later=a.last[i]+b.last;
        b.pushed=b.last+a.carry[i]; b.p=a.pos[i];
        if(b.pushed.x!=0 || b.pushed.y!=0) {
            b.p=b.p+b.pushed;
            b.p.x=clamp(b.p.x,-4800.f,4800.f);
            b.p.y=clamp(b.p.y,-4200.f,4200.f);
        }
    }
    void counters(int i) {
        auto& a=*in; auto& b=result[i];
        V delta=b.p-a.prev[i]; b.v=delta*20;
        double d2=delta.sq(), still=a.speed[i]/20*.25, run=a.speed[i]/20*.6;
        b.still=d2>=still*still ? 0 : min(200,a.still[i]+1);
        b.run=a.engaged[i] ? 0 : d2>=run*run ? min(200,a.run[i]+1) : max(0,a.run[i]-4);
    }
    void consume() {
        for(;;) {
            int start=next.fetch_add(block,memory_order_relaxed);
            if(start>=n) return;
            for(int i=start;i<min(n,start+block);++i) {
                switch(stage) {
                    case 0: apply(i,grid.separation(*in,i,radius)); counters(i); break;
                    case 1: pushes[i]=grid.separation(*in,i,radius); break;
                    case 2: apply(i,pushes[i]); break;
                    case 3: counters(i); break;
                }
            }
        }
    }
};

// Total lanes INCLUDE the owner. One persistent team, no nested waits.
class Pool {
    mutex m;
    condition_variable begin,done;
    vector<thread> threads;
    Work& job;
    int epoch=0, pending=0;
    bool stop=false;
    void worker() {
        unique_lock lock(m);
        int seen=0;
        for(;;) {
            begin.wait(lock,[&]{return stop || epoch!=seen;});
            if(stop) return;
            seen=epoch;
            lock.unlock();
            job.consume();
            lock.lock();
            if(--pending==0) done.notify_one();
        }
    }
public:
    Pool(int lanes,Work& owner):job(owner) {
        for(int i=1;i<lanes;i++) threads.emplace_back([this]{worker();});
    }
    void run(int stage) {
        job.stage=stage;
        job.next.store(0,memory_order_relaxed);
        if(threads.empty()) {job.consume(); return;}
        {
            lock_guard lock(m);
            ++epoch; pending=int(threads.size());
        }
        begin.notify_all();
        job.consume();
        unique_lock lock(m);
        done.wait(lock,[&]{return pending==0;});
    }
    ~Pool(){
        { lock_guard lock(m); stop=true; }
        begin.notify_all();
        for(auto& t:threads) t.join();
    }
};

int main(int argc,char** argv) {
    if(argc<4) return 2;
    auto frames=load(argv[1]);
    int lanes=stoi(argv[2]), rep=stoi(argv[3]);
    string mode=argc>=5 ? argv[4] : "fused";
    if(lanes<1 || lanes>64 || (mode!="fused" && mode!="packed" && mode!="split")) return 2;
    Work w;
    if(argc>=6) w.block=stoi(argv[5]);
    if(w.block<=0 || w.block>10000) return 2;
    Pool team(lanes,w);
    for(int k=-6;k<int(frames.size());k++) {
        auto& f=frames[k<0 ? k+6 : k];
        auto t0=Clock::now();
        w.prepare(f,mode=="packed");
        auto t1=Clock::now();
        if(mode=="split") { team.run(1); team.run(2); team.run(3); }
        else team.run(0);
        auto t2=Clock::now();
        for(int i=0;i<w.n;++i) {
            auto fields=w.result[i].fields();
            for(int j=0;j<14;++j) if(fields[j]!=f.expected[i][j]) {
                cerr.precision(17);
                cerr<<"Mismatch "<<k<<" row "<<i<<" field "<<j<<" want "<<f.expected[i][j]<<" got "<<fields[j]<<'\n';
                return 1;
            }
        }
        if(k>=0) cout<<f.input.size()<<','<<lanes<<','<<rep<<','<<mode<<','<<w.block<<','<<k<<','
                    <<chrono::duration_cast<chrono::nanoseconds>(t1-t0).count()<<','
                    <<chrono::duration_cast<chrono::nanoseconds>(t2-t1).count()<<'\n';
    }
}
