# فحص حي لمصادر منصّاتي من خوادم البناء: يطبع شكل الردود المهمة ويتأكد أن الحقول التي يقرأها الكود موجودة
import json, re, urllib.request, urllib.parse, gzip, io, sys, time
out = []
def log(*a): out.append(' '.join(str(x) for x in a))
def tm(path, **p):
    p['api_key'] = KEY
    u = 'https://api.themoviedb.org/3' + path + '?' + urllib.parse.urlencode(p)
    t = time.time()
    with urllib.request.urlopen(u, timeout=20) as r: j = json.load(r)
    log(f'  [{time.time()-t:.2f}s] {path}')
    return j
def check(name, cond): log(('OK   ' if cond else 'FAIL ') + name)
# ملف تقييمات آي إم دي بي
try:
    t = time.time()
    raw = urllib.request.urlopen('https://datasets.imdbws.com/title.ratings.tsv.gz', timeout=60).read()
    lines = gzip.decompress(raw).decode().splitlines()
    rows = {l.split('\t')[0]: l.split('\t')[1:] for l in lines[1:]}
    kept = sum(1 for v in rows.values() if int(v[1]) >= 5)
    check('imdb ratings size=%.1fMB rows=%d kept(>=5 votes)=%d header=%r (%.1fs)' % (len(raw) / 1e6, len(rows), kept, lines[0], time.time() - t), len(rows) > 100000)
    check('Breaking Bad rating=%s' % rows.get('tt0903747'), 'tt0903747' in rows)
except Exception as ex:
    log('FAIL imdb exception:', repr(ex))
# الرابط المباشر من المصدر القديم
try:
    q = 'query S($country: Country!, $lang: Language!, $filter: TitleFilter) { popularTitles(country: $country, first: 6, filter: $filter) { edges { node { id objectType content(country: $country, language: $lang) { title originalReleaseYear externalIds { imdbId } } offers(country: $country, platform: WEB) { monetizationType standardWebURL availableTo subtitleLanguages audioLanguages package { shortName clearName } } } } } }'
    body = json.dumps({'query': q, 'variables': {'country': 'AE', 'lang': 'en', 'filter': {'searchQuery': 'Breaking Bad', 'objectTypes': ['SHOW']}}}).encode()
    req = urllib.request.Request('https://apis.justwatch.com/graphql', data=body, headers={'Content-Type': 'application/json', 'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)', 'Origin': 'https://www.justwatch.com', 'Referer': 'https://www.justwatch.com/'})
    j = json.load(urllib.request.urlopen(req, timeout=20))
    if 'errors' in j: log('FAIL jw errors', json.dumps(j['errors'])[:400])
    n = j['data']['popularTitles']['edges'][0]['node']
    check('jw match imdb=%s offers=%s' % (n['content']['externalIds']['imdbId'], [(o['package']['clearName'], o['monetizationType'], (o['standardWebURL'] or '')[:50]) for o in n['offers']][:5]), bool(n['offers']))
    pq = json.dumps({'query': 'query P($country: Country!) { packages(country: $country, platform: WEB, includeAddons: false) { shortName clearName technicalName } }', 'variables': {'country': 'AE'}}).encode()
    pj = json.load(urllib.request.urlopen(urllib.request.Request('https://apis.justwatch.com/graphql', data=pq, headers=dict(req.headers)), timeout=20))
    check('jw packages=%d sample=%s' % (len(pj['data']['packages']), [p['clearName'] for p in pj['data']['packages'][:12]]), True)
except Exception as ex:
    log('FAIL jw exception:', repr(ex))
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
print('\n'.join(out))
