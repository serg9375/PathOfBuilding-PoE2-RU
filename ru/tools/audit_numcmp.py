import sys,collections
sys.stdout.reconfigure(encoding="utf-8")
def load(d):
    m=collections.defaultdict(collections.Counter)
    for l in open(d+"/numbers.tsv",encoding="utf-8"):
        p=l.rstrip("\n").split("\t")
        if len(p)>=3: m[p[0]][(p[1],p[2])]+=1
    return m
a,b=load(sys.argv[1]),load(sys.argv[2])
bad=0
for s in sorted(set(a)|set(b)):
    if a[s]!=b[s]:
        bad+=1; print(s,"RU-EN",list((a[s]-b[s]).items())[:4],"EN-RU",list((b[s]-a[s]).items())[:4])
print("scenes",len(set(a)|set(b)),"differ",bad)
