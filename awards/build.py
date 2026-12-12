# يبني قائمة الأعمال الفائزة بالجوائز من ويكي بيانات (بيانات مفتوحة، بدون مفاتيح) لتطبيق منصّاتي
import json, urllib.request, urllib.parse, sys, time, re, datetime
UA = {'User-Agent': 'MansatiAwards/1.0 (personal app; weekly)', 'Accept': 'application/sparql-results+json'}
GROUPS = [('oscars', 'Q19020', 'الأوسكار'), ('globes', 'Q1011547', 'غولدن غلوب'), ('emmys', 'Q1044427', 'إيمي'),
          ('bafta', 'Q732997', 'بافتا'), ('palme', 'Q179808', 'السعفة الذهبية — كان'), ('lion', 'Q209459', 'الأسد الذهبي — فينيسيا'),
          ('bear', 'Q154590', 'الدب الذهبي — برلين'), ('sag', 'Q268200', 'نقابة الممثلين'), ('critics', 'Q7585305', 'اختيار النقاد')]
TPL = '''SELECT DISTINCT ?work ?tm ?tt ?award ?awardLabel ?year WHERE {
  { ?award wdt:P31 wd:%s } UNION { ?award wdt:P279 wd:%s } UNION { VALUES ?award { wd:%s } }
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
# الجوائز التي يفشل طلبها هذا الأسبوع تبقى من القائمة السابقة
try:
    prev = json.load(urllib.request.urlopen(urllib.request.Request('https://raw.githubusercontent.com/aalhosani10001-maker/WEB/awards/awards.json', headers={'User-Agent': UA['User-Agent']}), timeout=30))
except Exception: prev = None
for gi, (key, qid, name) in enumerate(GROUPS):
    if gi: time.sleep(90)
    try: res = sparql(TPL % (qid, qid, qid))
    except Exception as e:
        kept = 0
        if prev:
            pk = [g['k'] for g in prev['groups']]
            if key in pk:
                pgi = pk.index(key)
                for tid, g, y, c in prev['rows']:
                    if g != pgi: continue
                    cn = prev['cats'][c] if c < len(prev['cats']) else ''
                    if cn not in catIdx: catIdx[cn] = len(cats); cats.append(cn)
                    k = (tid, gi, y, catIdx[cn])
                    if k not in seen: seen.add(k); rows.append([tid, gi, y, catIdx[cn]]); kept += 1
        report.append(f'{key}: FAIL {e!r} (kept {kept} from last week)'); continue
    n0 = len(rows)
    for r in res:
        tid = ('m:' + r['tm']['value']) if 'tm' in r else ('s:' + r['tt']['value'])
        if not re.fullmatch(r'[ms]:\d+', tid): continue
        y = int(r['year']['value']) if 'year' in r else 0
        c = short(r.get('awardLabel', {}).get('value', ''))
        if c not in catIdx: catIdx[c] = len(cats); cats.append(c)
        k = (tid, gi, y, catIdx[c])
        if k in seen: continue
        seen.add(k); rows.append([tid, gi, y, catIdx[c]])
    report.append(f'{key}: {len(res)} results -> {len(rows) - n0} rows')
    print(report[-1], flush=True)
out = {'updated': datetime.date.today().isoformat(), 'groups': [{'k': k, 'n': n} for k, _, n in GROUPS], 'cats': cats, 'rows': rows}
json.dump(out, open(sys.argv[1], 'w'), ensure_ascii=False, separators=(',', ':'))
open(sys.argv[2], 'w').write('\n'.join(report) + '\n')
if len(rows) < 1000: sys.exit('too few rows')
