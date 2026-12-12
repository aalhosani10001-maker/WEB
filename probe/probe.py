# فحص حي: قائمة الفائزين بالجوائز من ويكي بيانات (بدون أي مفاتيح)
import json, urllib.request, urllib.parse, sys, time
out = []
def log(*a): out.append(' '.join(str(x) for x in a))
UA = {'User-Agent': 'MansatiProbe/1.0 (personal app)', 'Accept': 'application/sparql-results+json'}
def sparql(q):
    u = 'https://query.wikidata.org/sparql?' + urllib.parse.urlencode({'query': q, 'format': 'json'})
    t = time.time()
    with urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=70) as r: raw = r.read()
    return json.loads(raw)['results']['bindings'], len(raw), time.time() - t
def search(s):
    u = 'https://www.wikidata.org/w/api.php?' + urllib.parse.urlencode({'action': 'wbsearchentities', 'search': s, 'language': 'en', 'format': 'json', 'limit': 3})
    j = json.load(urllib.request.urlopen(urllib.request.Request(u, headers={'User-Agent': UA['User-Agent']}), timeout=20))
    return [(x['id'], x.get('label'), x.get('description')) for x in j.get('search', [])]
for s in ['Academy Awards', 'Golden Globe Awards', 'Primetime Emmy Awards', 'British Academy Film Awards', 'Palme d\'Or', 'Golden Lion', 'Golden Bear', 'Critics\' Choice Movie Awards', 'Screen Actors Guild Awards', 'Primetime Emmy Award for Outstanding Drama Series', 'British Academy Television Awards']:
    try: log('SEARCH', s, '->', search(s))
    except Exception as e: log('SEARCH FAIL', s, repr(e))
TPL = '''SELECT ?work ?tm ?tt ?award ?awardLabel ?year WHERE {
  { ?award wdt:P31 wd:%s } UNION { VALUES ?award { wd:%s } }
  { ?work p:P166 ?st . ?st ps:P166 ?award . } UNION { ?p p:P166 ?st . ?st ps:P166 ?award ; pq:P1686 ?work . }
  OPTIONAL { ?st pq:P585 ?d1 } OPTIONAL { ?st pq:P805 ?ev . ?ev wdt:P585 ?d2 }
  BIND(YEAR(COALESCE(?d1, ?d2)) AS ?year)
  OPTIONAL { ?work wdt:P4947 ?tm } OPTIONAL { ?work wdt:P4983 ?tt }
  FILTER(BOUND(?tm) || BOUND(?tt))
  SERVICE wikibase:label { bd:serviceParam wikibase:language "ar,en". }
}'''
for name, g in [('oscars', 'Q19020'), ('globes', 'Q1011547'), ('emmys', 'Q1044427'), ('palme', 'Q179808'), ('lion', 'Q209459'), ('bear', 'Q154590')]:
    try:
        rows, size, dt = sparql(TPL % (g, g))
        works = {r['work']['value'] for r in rows}
        yrs = [int(r['year']['value']) for r in rows if 'year' in r]
        noy = sum(1 for r in rows if 'year' not in r)
        tv = sum(1 for r in rows if 'tt' in r)
        aw = {}
        for r in rows: aw[r['awardLabel']['value']] = aw.get(r['awardLabel']['value'], 0) + 1
        log(f'GROUP {name} {g}: rows={len(rows)} works={len(works)} tv_rows={tv} years={min(yrs) if yrs else None}-{max(yrs) if yrs else None} no_year={noy} size={size/1e3:.0f}KB time={dt:.1f}s')
        log('   cats:', sorted(aw.items(), key=lambda x: -x[1])[:12])
        recent = sorted([r for r in rows if 'year' in r], key=lambda r: -int(r['year']['value']))[:6]
        for r in recent: log('   ', r['year']['value'], r['awardLabel']['value'], 'tm=' + r.get('tm', {}).get('value', '-'), 'tt=' + r.get('tt', {}).get('value', '-'))
    except Exception as e:
        log('GROUP FAIL', name, repr(e)[:300])
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
print('\n'.join(out))
