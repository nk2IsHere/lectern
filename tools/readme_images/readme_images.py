#!/usr/bin/env python3
"""The README's pictures, composed from frames of our renderer.

The pictures are works of ours made from the game. They are frames that the
player renders from the game folder, cropped, framed and graded in our own style,
with our logo and type. The frames themselves stay in the data folder and
do not go into git. The tool has two steps.

    python3 tools/readme_images/readme_images.py --player=<mcsm_player binary>

runs the player unattended and silent, one run after another. It captures
each episode in SHOTS at its moments, then runs the main menu in real time and
presses through its pages. The frames go into --work, by default
`$MCSM_DATA/evidence/readme_images/frames`. Each run reads the game folder
through a data folder of links in --work, so it writes no settings, saves or
runs into the real data folder.

    python3 tools/readme_images/readme_images.py --compose

makes the pictures from the kept frames into --out, `docs/images` by
default, as `hero.png`, `season-one.png`, `season-two.png` and
`main-menu.png`. `--font` gives the type's font file, Avenir Next of macOS by
default.

Needs Pillow and numpy.
"""
import argparse
import os
import shutil
import subprocess
import sys
import time

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))

# The moments of each episode's capture, in seconds of a new game on choice
# set A, and the box of the frame that a picture keeps, as fractions of the
# frame (left, top, right, bottom). The boxes leave out the subtitles.
SHOTS = {
    's1_heroes': dict(episode='ep101', at=99.0, box=(0.0, 0.0, 1.0, 0.86), anchor=(0.5, 0.1)),
    's1_treehouse': dict(episode='ep101', at=135.0, box=(0.0, 0.0, 1.0, 1.0)),
    's2_hero': dict(episode='ep201', at=52.0, box=(0.0, 0.0, 1.0, 0.86)),
    's2_scene': dict(episode='ep201', at=160.0, box=(0.0, 0.0, 1.0, 1.0)),
}
CAPTURE_SIZE = '3840x2160'

# The presses of the main menu's run and the page that the picture shows,
# counted from the first saved page. A page is saved before each press, so
# page 3 is the episode select with Season One's first episode selected. The
# presses wait for the live backdrop, which takes about 20 s to show.
MENU_PRESSES = 'down,up,episodes,back'
MENU_PAGE = 3
MENU_PRESS_MS = '12000'

# The grade of every picture is a soft S-curve with cool shadows, warm
# highlights, a little more colour and a vignette.
GRADE = dict(contrast=1.1, pivot=0.42, sat=1.08, shadow=(0.0, 0.012, 0.035), light=(0.03, 0.012, -0.02),
             vignette=0.38)

# The hero's title and tagline.
TITLE = 'Lectern'
TAGLINE = 'Minecraft: Story Mode S1 and S2 on an open source engine with mods'

INK = (246, 244, 236)
ACCENT = (120, 214, 196)


def data_farm(work):
    """Returns a data folder of links to the real one's game folder alone."""
    real = os.environ.get('MCSM_DATA') or os.path.join(REPO, 'data')
    farm = os.path.join(work, 'data')
    os.makedirs(farm, exist_ok=True)
    link = os.path.join(farm, 'converted')
    if not os.path.lexists(link):
        os.symlink(os.path.join(real, 'converted'), link)
    return farm


def run_player(cmd, env, log):
    with open(log, 'w') as f:
        subprocess.run(cmd, env=env, stdout=f, stderr=subprocess.STDOUT, timeout=1200, check=False)
    run = None
    for line in open(log, errors='replace'):
        if 'run trace: ' in line:
            run = line.split('run trace: ', 1)[1].strip()
    return run


def capture(player, work):
    """Captures the moments of SHOTS that [work] does not hold yet."""
    farm = data_farm(work)
    env = dict(os.environ, MCSM_DATA=farm, MCSM_BACKGROUND='1')
    episodes = sorted({s['episode'] for s in SHOTS.values()})
    for ep in episodes:
        shots = {k: s for k, s in SHOTS.items()
                 if s['episode'] == ep and not os.path.exists(os.path.join(work, f'{k}.png'))}
        if not shots:
            continue
        out = os.path.join(work, 'capture', ep)
        times = ','.join('%.2f' % s['at'] for s in shots.values())
        cmd = [player, f'--slice={farm}/converted/game/{ep}', f'--capture={out}', f'--at={times}',
               f'--size={CAPTURE_SIZE}', '--choices=A', '--background=on', '--audio=mute', '--saves=off']
        run_player(cmd, env, os.path.join(work, f'{ep}.log'))
        for name, s in shots.items():
            frame = os.path.join(out, 'frame_%.2f.png' % s['at'])
            if not os.path.exists(frame):
                raise SystemExit(f'{name}: no frame at {s["at"]} s in {out}; see {work}/{ep}.log.')
            shutil.copy(frame, os.path.join(work, f'{name}.png'))
        shutil.rmtree(out)


def menu(player, work):
    """Runs the main menu through MENU_PRESSES and keeps the page MENU_PAGE."""
    farm = data_farm(work)
    env = dict(os.environ, MCSM_DATA=farm, MCSM_BACKGROUND='1', MCSM_MENU_PRESS_MS=MENU_PRESS_MS)
    cmd = [player, '--menu', f'--menu-press={MENU_PRESSES}', '--window=1920x1080', '--shot-scale=display',
           '--background=on', '--audio=mute', '--saves=off']
    log = os.path.join(work, 'menu.log')
    runs = os.path.join(farm, 'runs')
    want = len(MENU_PRESSES.split(',')) + 1

    def saved():
        return sorted(d for d in os.listdir(runs) if d.startswith('menu-')) if os.path.isdir(runs) else []

    before = set(saved())
    # The menu runs until it is closed. It is stopped once it has saved a
    # page for each press and the last one, or after ten minutes.
    with open(log, 'w') as f:
        p = subprocess.Popen(cmd, env=env, stdout=f, stderr=subprocess.STDOUT)
        try:
            for _ in range(600):
                new = [d for d in saved() if d not in before]
                if new and len([n for n in os.listdir(os.path.join(runs, new[-1])) if n.endswith('.png')]) >= want:
                    time.sleep(5)
                    break
                if p.poll() is not None:
                    break
                time.sleep(1)
        finally:
            p.terminate()
            p.wait(timeout=60)
    pages = [d for d in saved() if d not in before]
    if not pages:
        raise SystemExit(f'The main menu saved no pages; see {log}.')
    folder = os.path.join(runs, pages[-1])
    shots = sorted(f for f in os.listdir(folder) if f.endswith('.png'))
    if len(shots) <= MENU_PAGE:
        raise SystemExit(f'The main menu saved {len(shots)} pages in {folder}; see {log}.')
    for i, shot in enumerate(shots):
        shutil.copy(os.path.join(folder, shot), os.path.join(work, f'menu_{i}.png'))


def load(path, box=(0, 0, 1, 1)):
    im = Image.open(path).convert('RGB')
    w, h = im.size
    im = im.crop((round(box[0] * w), round(box[1] * h), round(box[2] * w), round(box[3] * h)))
    return np.asarray(im, np.float32) / 255.0


def fill(a, w, h, anchor=(0.5, 0.5)):
    """Scales and crops [a] to cover w by h, the crop placed at [anchor] as
    fractions of the room left over in each direction.
    """
    im = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))
    s = max(w / im.width, h / im.height)
    im = im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS)
    x, y = round((im.width - w) * anchor[0]), round((im.height - h) * anchor[1])
    return np.asarray(im.crop((x, y, x + w, y + h)), np.float32) / 255.0


def grade(a, vignette=None):
    g = GRADE
    luma = a @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    a = luma[..., None] + (a - luma[..., None]) * g['sat']
    a = g['pivot'] + (a - g['pivot']) * g['contrast']
    t = np.clip(luma, 0, 1)[..., None]
    a = a + np.array(g['shadow'], np.float32) * (1 - t) ** 2 + np.array(g['light'], np.float32) * t ** 2
    h, w = a.shape[:2]
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    r = np.hypot((x / w - 0.5) * 2, (y / h - 0.5) * 2) / np.sqrt(2)
    v = g['vignette'] if vignette is None else vignette
    a = a * (1 - v * np.clip(r - 0.35, 0, 1) ** 1.6 / 0.65 ** 1.6)[..., None]
    return np.clip(a, 0, 1)


def to_image(a):
    return Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))


def font(path, size, index):
    return ImageFont.truetype(path, size, index=index)


def hero(work, font_path, out):
    """Season One at the left and Season Two at the right, met at a slanted
    seam, with the logo and the title over a shade at the bottom left.
    """
    w, h = 2400, 900
    # Each season fills a part of the picture a little wider than its half,
    # under the seam.
    part = round(w * 0.6)
    left, right = (grade(fill(load(os.path.join(work, f'{k}.png'), SHOTS[k]['box']), part, h,
                              SHOTS[k].get('anchor', (0.5, 0.5))), vignette=0.3) for k in ('s1_heroes', 's2_hero'))
    left = np.concatenate([left, np.zeros((h, w - part, 3), np.float32)], 1)
    right = np.concatenate([np.zeros((h, w - part, 3), np.float32), right], 1)
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    seam = w * 0.5 + (y - h / 2) * 0.18 - x
    m = np.clip(seam / 2.0 + 0.5, 0, 1)[..., None]
    a = left * m + right * (1 - m)
    line = np.clip(1 - np.abs(seam) / 4.0, 0, 1)[..., None]
    a = a * (1 - line) + np.array(INK, np.float32) / 255 * line
    # A dark band at the bottom holds the title.
    band = np.clip((y / h - 0.5) / 0.5, 0, 1) ** 1.4
    a = a * (1 - 0.82 * band[..., None])
    im = to_image(a).convert('RGBA')
    logo = Image.open(os.path.join(REPO, 'docs', 'logo.png')).convert('RGBA')
    lh = 190
    logo = logo.resize((round(logo.width * lh / logo.height), lh), Image.LANCZOS)
    im.alpha_composite(logo, (80, h - lh - 60))
    d = ImageDraw.Draw(im)
    tx = 80 + logo.width + 40
    d.text((tx, h - 258), TITLE, font=font(font_path, 128, 2), fill=INK)
    # The tagline keeps left of the seam. A smaller size is taken while it
    # does not fit.
    room = w * 0.5 + h * 0.5 * 0.18 - 40 - tx
    size = 34
    while size > 24 and d.textlength(TAGLINE, font=font(font_path, size, 5)) > room:
        size -= 1
    d.text((tx + 4, h - 108), TAGLINE, font=font(font_path, size, 5), fill=INK)
    labels = font(font_path, 28, 2)
    d.text((64, 52), 'SEASON ONE', font=labels, fill=INK)
    tw = d.textlength('SEASON TWO', font=labels)
    d.text((w - 64 - tw, 52), 'SEASON TWO', font=labels, fill=INK)
    im.convert('RGB').save(os.path.join(out, 'hero.png'), optimize=True)


def scene(work, name, out_name, out):
    w, h = 1600, 900
    a = grade(fill(load(os.path.join(work, f'{name}.png'), SHOTS[name]['box']), w, h), vignette=0.3)
    to_image(a).save(os.path.join(out, out_name), optimize=True)


def menu_picture(work, out):
    """The main menu as a window with round corners and a shadow, over a
    blurred and darkened copy of itself.
    """
    w, h = 2400, 1400
    shot = to_image(load(os.path.join(work, f'menu_{MENU_PAGE}.png')))
    ww = 2040
    win = shot.resize((ww, round(shot.height * ww / shot.width)), Image.LANCZOS)
    back = to_image(grade(fill(np.asarray(shot, np.float32) / 255, w, h), vignette=0.6))
    back = back.filter(ImageFilter.GaussianBlur(40))
    back = Image.eval(back, lambda c: int(c * 0.45))
    x, y = (w - win.width) // 2, (h - win.height) // 2
    mask = Image.new('L', win.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, win.width - 1, win.height - 1), 26, fill=255)
    shadow = Image.new('L', (w, h), 0)
    shadow.paste(mask, (x, y + 24))
    shadow = shadow.filter(ImageFilter.GaussianBlur(36))
    im = back.convert('RGBA')
    dark = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    dark.putalpha(Image.eval(shadow, lambda c: int(c * 0.7)))
    im.alpha_composite(dark)
    im.paste(win, (x, y), mask)
    border = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(border).rounded_rectangle((x, y, x + win.width - 1, y + win.height - 1), 26,
                                             outline=(255, 255, 255, 46), width=2)
    im.alpha_composite(border)
    im.convert('RGB').save(os.path.join(out, 'main-menu.png'), optimize=True)


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('--player', help='The player binary. Needed unless --compose.')
    p.add_argument('--work', help='The folder of the frames. $MCSM_DATA/evidence/readme_images/frames by default.')
    p.add_argument('--compose', action='store_true', help='Makes the pictures from the kept frames only.')
    p.add_argument('--out', default=os.path.join(REPO, 'docs', 'images'), help='The pictures\' folder.')
    p.add_argument('--font', default='/System/Library/Fonts/Avenir Next.ttc', help='The type\'s font file.')
    p.add_argument('--only', help='Runs one step: capture or menu.')
    args = p.parse_args()
    data = os.environ.get('MCSM_DATA') or os.path.join(REPO, 'data')
    work = os.path.abspath(args.work or os.path.join(data, 'evidence', 'readme_images', 'frames'))
    os.makedirs(work, exist_ok=True)
    if not args.compose:
        if not args.player:
            raise SystemExit('Give the player binary with --player, or --compose to use kept frames.')
        if args.only in (None, 'capture'):
            capture(os.path.abspath(args.player), work)
        if args.only in (None, 'menu'):
            menu(os.path.abspath(args.player), work)
    os.makedirs(args.out, exist_ok=True)
    hero(work, args.font, args.out)
    scene(work, 's1_treehouse', 'season-one.png', args.out)
    scene(work, 's2_scene', 'season-two.png', args.out)
    menu_picture(work, args.out)
    print(f'The pictures are in {args.out}.')


if __name__ == '__main__':
    sys.exit(main())
