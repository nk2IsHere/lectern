#!/usr/bin/env python3
"""S1's episode art in S2's look, rendered from S1's own episode menu scene.

S1 ships no picture per episode. Its episode menu is the 3D scene
ui_diorama, with each episode's characters posed in a set of their own. For
each episode this tool runs the player on S1's main menu, walks the diorama
to the episode as the episode menu does, stops the scene's time and shoots
layer frames with alpha at RENDER, twice the page's size. The art run
magnifies the textures by their nearest texel. The layers hold the set, the
characters cut by the props in front of them and the characters whole
(diorama.LAYERS). It then makes the episode's page picture (3840 by 2160)
and card (640 by 360) in S2's key art look (look.py) and writes them into
the UI mod's S1 folder, which the main menu reads through the S1 overlay:

    python3 apps/mcsm_player/tool/episode_art/episode_art.py --player=<mcsm_player binary>

writes `mods/ui/s1/textures/episode_art_<overlay>.png` and `…_card.png` for
each episode, `ep101` to `ep108`. The player runs on the game folder,
`$MCSM_DATA/converted/game`. `--episodes=1,5` makes some, `--work=<dir>`
keeps the layer frames there and `--compose` makes the pictures again from
kept frames without running the player. `--sheet=<png>` also writes every
page and card on one sheet to look at. Each run is unattended and silent,
about two minutes long, one after another. A composition takes about 7 GB
of memory.

Needs Pillow, numpy, scipy and zstandard. `--oxipng` also compresses the
pictures losslessly with the oxipng module (pip's pyoxipng).
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(HERE))))
sys.path.insert(0, HERE)
import diorama  # noqa: E402
import look  # noqa: E402

# Per episode, the camera's wider view and the framing where the automatic
# one reads badly (look.frame). A wider view leaves room left of the
# characters for the page's title.
FRAMING = {1: {'fov': 1.65}, 4: {'fov': 1.6}, 5: {'fov': 1.3}, 6: {'fov': 1.5}, 7: {'fov': 1.6}, 8: {'fov': 1.6},
           # The camera looks at Magnus and Ellie in the middle of its view,
           # tall from head to foot. The crop leaves their feet out.
           2: {'fov': 1.75, 'frame': {'zoom': 1.45, 'x': 0.36, 'y': 0.54}},
           # The Endermen fill the frame's sides. The crop frames Jesse and
           # Lukas between them.
           3: {'fov': 1.4, 'frame': {'zoom': 1.5, 'x': 0.35, 'y': 0.36}}}

# The frames' size. The automatic crop takes at least half of the frame's
# width (look.ZOOM_MOST), which leaves at least one frame pixel for each
# page pixel.
RENDER = (7680, 4320)

# Seconds after the Hold chore for the camera to come to rest.
SETTLE = float(os.environ.get('EPISODE_ART_SETTLE', '3'))


def game_dir():
    data = os.environ.get('MCSM_DATA') or os.path.join(REPO, 'data')
    return os.path.join(data, 'converted', 'game')


def link_game(game, work):
    """Returns a game folder of links to S1's season and its first episode
    alone. The UI mod and the other overlays stay out, so the main menu is
    S1's own.
    """
    farm = os.path.join(work, 'game')
    os.makedirs(farm, exist_ok=True)
    for name in ('s1', 'ep101'):
        dst = os.path.join(farm, name)
        if not os.path.lexists(dst):
            os.symlink(os.path.join(game, name), dst)
    return os.path.join(farm, 'ep101')


def render(player, slice_dir, n, out, log):
    """Runs the player for episode [n] and copies its layer frames to [out]."""
    scene = diorama.Diorama(slice_dir)
    fov = FRAMING.get(n, {}).get('fov', 1.0)
    text, shots, until = diorama.route(scene, n, slice_dir, settle=SETTLE, fov_scale=fov, window=RENDER)
    os.makedirs(out, exist_ok=True)
    route = os.path.join(out, 'route.jsonl')
    open(route, 'w').write(text)
    env = dict(os.environ, MCSM_BACKGROUND='1', MCSM_ART_SCENES='ui_diorama.scene')
    times = ','.join('%.2f' % shots[k] for k in diorama.LAYERS)
    cmd = [player, f'--route={route}', '--background=on', '--saves=off', '--audio=mute',
           f'--shot-at={times}', '--shot-scale=frame', f'--until={until:.1f}']
    # The player reads the declarations and the UI mod of the checkout that
    # it runs in.
    with open(log, 'w') as f:
        subprocess.run(cmd, env=env, cwd=REPO, stdout=f, stderr=subprocess.STDOUT, timeout=900, check=False)
    run = None
    for line in open(log, errors='replace'):
        if 'run trace: ' in line:
            run = line.split('run trace: ', 1)[1].strip()
    if run is None:
        raise SystemExit(f'Ep{n}: the player wrote no run folder; see {log}.')
    taken = sorted(os.listdir(os.path.join(run, 'shots'))) if os.path.isdir(os.path.join(run, 'shots')) else []
    if len(taken) != len(diorama.LAYERS):
        raise SystemExit(f'Ep{n}: {len(taken)} of {len(diorama.LAYERS)} shots in {run}; see {log}.')
    for name, shot in zip(diorama.LAYERS, taken):
        shutil.copy(os.path.join(run, 'shots', shot), os.path.join(out, f'{name}.png'))
    shutil.rmtree(run)


def compose(frames_dir, n):
    box = look.view_box(os.path.join(frames_dir, 'full.png'))
    L = {k: look.load(os.path.join(frames_dir, f'{k}.png'), box) for k in diorama.LAYERS}
    f = FRAMING.get(n, {})
    page, card, masks, fact = look.make(L, f.get('frame'))
    # The layers fit together only when the characters held still between
    # them. Particles go on moving.
    near = L['whole'][..., 3] > look.EDGE
    fact['moved'] = round(float(abs(L['full'] - L['still']).max(2)[near].max()), 3)
    if fact['moved'] > 0.02:
        print(f'Ep{n}: the scene moved between the layers by {fact["moved"]}. The layers may not fit.', flush=True)
    return page, card, masks, fact


def sheet(made, path):
    """Writes every page at half size with its card at its size beside it."""
    tw, th = 960, 540
    cw = max(Image.open(card).size[0] for _, card in made)
    im = Image.new('RGB', (tw + 20 + cw, len(made) * (th + 10)), (18, 18, 18))
    for i, (page, card) in enumerate(made):
        im.paste(Image.open(page).convert('RGB').resize((tw, th), Image.LANCZOS), (0, i * (th + 10)))
        im.paste(Image.open(card).convert('RGB'), (tw + 10, i * (th + 10)))
    im.save(path)


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    p.add_argument('--player', help='The player binary. Needed unless --compose.')
    p.add_argument('--episodes', default='1,2,3,4,5,6,7,8', help='The episodes, by number. All eight by default.')
    p.add_argument('--game', default=None, help='The game folder. $MCSM_DATA/converted/game by default.')
    p.add_argument('--work', default=None, help='Keeps the layer frames in this folder. A temporary one by default.')
    p.add_argument('--compose', action='store_true', help='Makes the pictures from the kept layer frames only.')
    p.add_argument('--out', default=None, help='The art folder. The UI mod\'s mods/ui/s1 by default.')
    p.add_argument('--sheet', default=None, help='Also writes every page and card on one sheet to this file.')
    p.add_argument('--oxipng', action='store_true', help='Compresses the pictures with the oxipng module.')
    a = p.parse_args()
    game = a.game or game_dir()
    out = os.path.join(a.out or os.path.join(REPO, 'mods', 'ui', 's1'), 'textures')
    episodes = [int(x) for x in a.episodes.split(',') if x]
    if a.compose and not a.work:
        raise SystemExit('--compose reads the layer frames of --work; give the folder.')
    if not a.compose and not a.player:
        raise SystemExit('Give the player binary with --player, or --compose with --work.')
    work = a.work or tempfile.mkdtemp(prefix='episode_art_')
    os.makedirs(out, exist_ok=True)
    slice_dir = None if a.compose else link_game(game, work)
    made = []
    for n in episodes:
        frames = os.path.join(work, f'ep{100 + n}')
        if not a.compose:
            print(f'Ep{n}: rendering', flush=True)
            render(a.player, slice_dir, n, frames, os.path.join(work, f'ep{100 + n}.log'))
        page, card, _, fact = compose(frames, n)
        stem = os.path.join(out, f'episode_art_ep{100 + n}')
        look.save(page, stem + '.png', a.oxipng)
        look.save(card, stem + '_card.png', a.oxipng)
        made.append((stem + '.png', stem + '_card.png'))
        print(f'Ep{n}: {stem}.png, line {fact["line"]}, crop {fact["crop"]} of {fact["frame"]}', flush=True)
    if a.sheet:
        sheet(made, a.sheet)
    if not a.work:
        shutil.rmtree(work)


if __name__ == '__main__':
    main()
