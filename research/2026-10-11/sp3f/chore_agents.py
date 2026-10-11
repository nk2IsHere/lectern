#!/usr/bin/env python3
"""Dump a chore JSON's agents: attachment, resources (name, kind, value tracks with samples).

Usage: chore_agents.py <chore.json> [agentFilter]
Reads the mcsm json mirror of a .chore (no game data embedded here).
"""
import json
import sys


def sym(s):
    if isinstance(s, dict):
        return s.get('name') or s.get('file') or s.get('$sym') or s.get('$handle')
    return s


def tracks(anim):
    out = []
    if not anim or not isinstance(anim, dict):
        return out
    ex = anim.get('$extra') or {}
    for v in ex.get('values', []):
        base = v.get('Baseclass_AnimatedValueInterface<T>', {}).get(
            'Baseclass_AnimationValueInterfaceBase', {})
        nm = sym(base.get('mName'))
        samples = v.get('mSamples', [])
        out.append((v.get('$type'), nm, samples))
    return out


def main():
    d = json.load(open(sys.argv[1]))
    flt = sys.argv[2] if len(sys.argv) > 2 else None
    ex = d['root']['$extra']
    res = ex['resources']
    print('chore', d['root']['mName'], 'len', d['root']['mLength'])
    for a in ex['agents']:
        if flt and flt.lower() not in a['mAgentName'].lower():
            continue
        att = a['mAttachment']
        print('== agent', a['mAgentName'], 'actor', a['mAABinding'].get('mActorName'))
        if att.get('mbDoAttach'):
            print('   ATTACH', json.dumps(att))
        for i in a['mResources']:
            r = res[i]
            nm = sym(r['mResName'])
            print('   res %d %s prio=%s flags=%s len=%.3f agentRes=%s embedded=%s enabled=%s' % (
                i, nm, r['mPriority'], r['mFlags'], r['mResLength'], r['mbIsAgentResource'],
                r['mbEmbedded'], r['mbEnabled']))
            for b in r.get('mBlocks', []):
                print('      block', json.dumps({k: v for k, v in b.items() if k != '$type'}))
            if r['mbIsAgentResource']:
                for t, n, s in tracks(r['mControlAnimation']):
                    print('      track', t, n, json.dumps(
                        [{k: v for k, v in x.items() if k != '$type'} for x in s])[:1500])


main()
