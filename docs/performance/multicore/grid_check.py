from gather import read,write,checks,reduce_row

summary=[]
hashes=[]
for n in (1200,2500,5000,10000):
    r=read("grid-"+str(n))
    assert len(r)==4 and [a["mode"] for a in r]==["default","grid","grid","default"]
    assert checks(read("ridge-"+str(n))[0])==checks(r[0])
    for a in r:
        assert checks(a)==checks(r[0])
        assert a["tick_hashes"]==r[0]["tick_hashes"] and len(a["tick_hashes"])==52
        summary.append(reduce_row(a))
        hashes.append(dict(fighters=n,mode=a["mode"],repeat=a["repeat"],
                           **{"t"+str(i+1):v for i,v in enumerate(a["tick_hashes"])}))
        print(n,a["mode"],a["repeat"],round(a["phase"]["morale"]["mean_us"]/1000,3),
              round(a["tick"]["mean_us"]/1000,3),round(a["tick"]["p95_us"]/1000,3))
write("grid",summary)
write("grid_ticks",hashes)
