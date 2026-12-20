"""For the website's screenshots only (branch claude/site-shots, never merged): the demo's books
become films and a show, each with its real TMDB poster and still, so every picture on screen
is real art. Looks the titles up through the app's own worker."""
import json, urllib.request, urllib.parse, sys
W = 'https://rooms.jordandf1.workers.dev'
def get(path, **q):
    url = W + path + ('?' + urllib.parse.urlencode(q) if q else '')
    r = urllib.request.Request(url, headers={'Origin': 'capacitor://localhost', 'User-Agent': 'site-shots'})
    return json.load(urllib.request.urlopen(r, timeout=30))
SWAP = {
    'book:1': ('movie', 'Dune: Part Two', 2024),
    'book:2': ('tv', 'Pachinko', 2022),
    'book:3': ('movie', 'The Holdovers', 2023),
    'book:30': ('movie', 'Talk to Me', 2023),
    'book:4': ('movie', 'Perfect Days', 2023),
    'book:5': ('movie', 'All of Us Strangers', 2023),
}
P = 'ios/Native/Rooms/Resources/demo.json'
d = json.load(open(P))
for w in d['works']:
    if w['id'] not in SWAP: continue
    kind, title, year = SWAP[w['id']]
    q = {'query': title, ('year' if kind == 'movie' else 'first_air_date_year'): year}
    res = get(f'/3/search/{kind}', **q)['results']
    if not res: sys.exit(f'nothing found for {title}')
    t = res[0]; tid = t['id']
    cr = get(f'/3/{kind}/{tid}/credits')
    det = get(f'/3/{kind}/{tid}')
    director = next((c['name'] for c in cr.get('crew', []) if c.get('job') == 'Director'), None) \
        or ', '.join(c['name'] for c in det.get('created_by', [])[:1]) or ''
    cast = ', '.join(c['name'] for c in cr.get('cast', [])[:3])
    w.update({'kind': 'film' if kind == 'movie' else 'tv', 'title': t.get('title') or t.get('name'), 'year': str(year),
              'creator': director, 'length': det.get('runtime') or (det.get('episode_run_time') or [55])[0],
              'cover': 'https://image.tmdb.org/t/p/w342' + t['poster_path']})
    w['meta'] = {'genres': [g['name'] for g in det.get('genres', [])][:2], 'overview': t.get('overview', '')[:240]}
    if t.get('backdrop_path'): w['meta']['backdrop'] = 'https://image.tmdb.org/t/p/w780' + t['backdrop_path']
    w['credits'] = {'director': director, 'cast': cast}
    print('swapped', w['id'], '->', w['title'], w['cover'])
for n in d['nows']:
    if n['work_id'] == 'book:2': n['at'] = 'S1 E5'
json.dump(d, open(P, 'w'), ensure_ascii=False, indent=1)
