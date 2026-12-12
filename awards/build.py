# يبني قائمة الأعمال الفائزة بالجوائز من ويكي بيانات (بيانات مفتوحة، بدون مفاتيح) لتطبيق منصّاتي
import json, urllib.request, urllib.parse, sys, time, re, datetime
UA = {'User-Agent': 'MansatiAwards/1.0 (personal app; weekly)', 'Accept': 'application/sparql-results+json'}
GROUPS = [('oscars', 'Q19020', 'الأوسكار'), ('globes', 'Q1011547', 'غولدن غلوب'), ('emmys', 'Q1044427', 'إيمي'),
          ('bafta', 'Q732997', 'بافتا'), ('palme', 'Q179808', 'السعفة الذهبية — كان'), ('lion', 'Q209459', 'الأسد الذهبي — فينيسيا'),
          ('bear', 'Q154590', 'الدب الذهبي — برلين'), ('sag', 'Q268200', 'نقابة الممثلين'), ('critics', 'Q7585305', 'اختيار النقاد')]
TPL = '''SELECT DISTINCT ?g ?work ?tm ?tt ?awardLabel ?year WHERE {
  VALUES ?g { %s }
  { ?award wdt:P31 ?g } UNION { ?award wdt:P279 ?g } UNION { BIND(?g AS ?award) }
  { ?work p:P166 ?st . ?st ps:P166 ?award . } UNION { ?p p:P166 ?st . ?st ps:P166 ?award ; pq:P1686 ?work . }
  OPTIONAL { ?st pq:P585 ?d1 } OPTIONAL { ?st pq:P805 ?ev . ?ev wdt:P585 ?d2 }
  BIND(YEAR(COALESCE(?d1, ?d2)) AS ?year)
  OPTIONAL { ?work wdt:P4947 ?tm } OPTIONAL { ?work wdt:P4983 ?tt }
  FILTER(BOUND(?tm) || BOUND(?tt))
  SERVICE wikibase:label { bd:serviceParam wikibase:language "ar,en". }
}'''
def sparql(q):
    u = 'https://query.wikidata.org/sparql?' + urllib.parse.urlencode({'query': q, 'format': 'json'})
    for attempt in range(5):
        try:
            with urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=90) as r: return json.load(r)['results']['bindings']
        except urllib.error.HTTPError as e:
            if e.code in (429, 502, 503, 504): print('retry', e.code, flush=True); time.sleep(75); continue
            raise
    raise RuntimeError('gave up')
def short(label):
    if not re.search('[؀-ۿ]', label): return ''
    m = re.search('ل(أفضل.*)$', label)
    if m: return m.group(1).strip()
    m = re.search('(أفضل.*)$', label)
    return m.group(1).strip() if m else ''
cats, catIdx, rows, seen, report = [], {}, [], set(), []
gidx = {qid: i for i, (_, qid, _) in enumerate(GROUPS)}
res = sparql(TPL % ' '.join('wd:' + q for _, q, _ in GROUPS))
count = [0] * len(GROUPS)
for r in res:
    gi = gidx.get(r['g']['value'].rsplit('/', 1)[-1])
    if gi is None: continue
    tid = ('m:' + r['tm']['value']) if 'tm' in r else ('s:' + r['tt']['value'])
    if not re.fullmatch(r'[ms]:\d+', tid): continue
    y = int(r['year']['value']) if 'year' in r else 0
    c = short(r.get('awardLabel', {}).get('value', ''))
    if c not in catIdx: catIdx[c] = len(cats); cats.append(c)
    k = (tid, gi, y, catIdx[c])
    if k in seen: continue
    seen.add(k); rows.append([tid, gi, y, catIdx[c]]); count[gi] += 1
report = [f'results={len(res)} rows={len(rows)}'] + [f'{GROUPS[i][0]}: {count[i]}' for i in range(len(GROUPS))]
print('\n'.join(report), flush=True)
out = {'updated': datetime.date.today().isoformat(), 'groups': [{'k': k, 'n': n} for k, _, n in GROUPS], 'cats': cats, 'rows': rows}
json.dump(out, open(sys.argv[1], 'w'), ensure_ascii=False, separators=(',', ':'))
open(sys.argv[2], 'w').write('\n'.join(report) + '\n')
if len(rows) < 1000: sys.exit('too few rows')
