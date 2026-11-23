"""carried.py <eventlog.json>...: how often each slot log's "Executing Dialog Node" events hold the Ep201 nodes later
episodes carry over (research/2026-11-21/ep201b/keys_run.txt's GUIDs; the id is Symbol("{GUID}"))."""
import json, sys, os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'ep201b', 'tools'))
import crc64
G = {"CookPie": "818E86B3-E667-4918-A58C-A62280D6ACF3", "CookCake": "82FDA73E-3EDB-4923-94CC-A768EECC34D7", "CookBoth": "EF14B4C7-AB11-4BFB-8054-139458E3D0E0", "PagodaStone": "5A472E26-8AB4-4B0E-AAE7-4F94FC7CE498", "PagodaWood": "FB1A2C98-6117-4CFD-A5F2-51CF84491937", "PagodaWool": "866CDB89-3DEF-4A37-8945-81E12046B451", "StellaRival": "75E3A175-3441-4B83-A49F-1F140F22B658", "Snuck": "16F14857-849F-4CA0-8617-C63DAF251B1D", "LeftRadar": "7CC084A3-2670-48FC-86C7-BF21DE8D0EAC", "Wall": "C628AA9B-7C0A-4200-9AF6-A63202C9BE74", "Jack": "05129650-9EF4-4B77-855D-58509DB4F8F4", "Pistons": "74C15C60-8029-49B7-876A-FCC8215D026F"}
S = {crc64.sym('{' + v + '}'): k for k, v in G.items()}
for p in sys.argv[1:]:
    n = {}
    for log in json.load(open(p))['logs']:
        for e in log['events']:
            if e.get('tag') == 'Executing Dialog Node' and e.get('data') in S: n[S[e['data']]] = n.get(S[e['data']], 0) + 1
    print(p.split('/')[-2], ';'.join('%s=%d' % kv for kv in sorted(n.items())))
