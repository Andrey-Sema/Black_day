import sys,subprocess,resource,json,time
t=time.monotonic()
p=subprocess.run(sys.argv[2:],check=True)
elapsed=time.monotonic()-t
r=resource.getrusage(resource.RUSAGE_CHILDREN)
with open(sys.argv[1],'w') as f:
    json.dump(dict(elapsed=elapsed, user=r.ru_utime, system=r.ru_stime, peak_kib=r.ru_maxrss, average_logical_cpus=(r.ru_utime+r.ru_stime)/elapsed, voluntary=r.ru_nvcsw,involuntary=r.ru_nivcsw),f)
