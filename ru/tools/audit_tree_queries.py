import json, sys, re
def clean(x):
    while '[' in x and '|' in x[x.index('['):] and ']' in x:
        a = x.index('['); b = x.index(']', a)
        inner = x[a + 1:b]
        x = x[:a] + inner.split('|')[-1] + x[b + 1:]
    return x


o = json.load(open(sys.argv[1] + '/ru/cache/audit/tree_oracle.json', encoding='utf-8'))
tree = json.load(open(sys.argv[1] + '/src/TreeData/0_5/tree.json', encoding='utf-8'))['nodes']
live = {n.get('stringId') for n in tree.values() if not n.get('unlockConstraint') and not n.get('isOnlyImage')}
MAGIC = '-().+*?[]^$%'
out = open(sys.argv[2], 'w', encoding='utf-8')
for sid, n in o.items():
    if sid not in live:
        continue
    if n['name_ru']:
        out.write('%s\t"%s"\n' % (sid, clean(n['name_ru'])))
        out.write('%s\t%s\n' % (sid, clean(n['name_ru']).upper()))
    for l in [clean(x) for x in n['ru'][:2]]:
        t = l.split(' ')
        k = next((j for j, x in enumerate(t) if re.search(r'\d', x)), -1)
        seg = t[k + 1:k + 4] if k >= 0 else t[:3]
        if len(' '.join(seg).strip(chr(0x2022) + ' ')) > 6 and not any(c in MAGIC for c in ' '.join(seg).strip(chr(0x2022) + ' ')):
            out.write('%s\t"%s"\n' % (sid, ' '.join(seg).strip(chr(0x2022) + ' ')))
