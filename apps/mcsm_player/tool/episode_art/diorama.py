"""The episode menu's 3D scene of S1, ui_diorama, read for the episode art.

The scene holds the eight episodes' sets side by side, each under its group
`ui_diorama_episode<n>`, with its characters under `…Characters` and its
set under `…Env` [SRC ui_diorama.scene]. The episode menu walks from one set
to the next with the scene's transition chores [SRC Menu_EpisodeSelect.lua].
"""
import json
import os
import struct
import zipfile

# The layer frames of a run in the order the route shows them, all of one
# still moment. They are everything, everything again a second later to show
# that the scene holds still, the set with the characters drawn as depth only
# to keep their shadows, the set without the characters, the characters with
# the set drawn as depth only to cut them where a prop is in front, and the
# characters alone. The window keeps the alpha of what a layer does not draw.
LAYERS = ('full', 'still', 'env', 'bare', 'chars', 'whole')

# The scene, its sky and its cameras.
SCENE = 'ui_diorama.scene'
SKY = ('obj_skydomeMC',)
CAMERAS = ('cam_ui_diorama', 'cam_ui_diorama_child')

# The game time of the first step, after the menu's boot and the scene's
# load. A step waits for the scene as well.
START = 8.0

# The frame's game time.
STEP = 0.033333

# Seconds each layer shows and the time into it of its shot. The replay may
# tick several frames at once, and the picture of a frame at the art's size
# lags its tick by more than a second.
LAYER_TIME = 4.0
SHOT_AT = 3.0


def _archived(archive, name):
    """Returns the bytes of [name] in the zip [archive]. The game folder's
    archives compress with zstd (method 93), which the zstandard module
    reads where zipfile does not.
    """
    with zipfile.ZipFile(archive) as z:
        info = z.getinfo(name)
        if info.compress_type != 93:
            return z.read(name)
    import zstandard
    with open(archive, 'rb') as f:
        f.seek(info.header_offset)
        head = f.read(30)
        f.seek(info.header_offset + 30 + struct.unpack('<H', head[26:28])[0] + struct.unpack('<H', head[28:30])[0])
        data = f.read(info.compress_size)
    return zstandard.ZstdDecompressor().decompress(data, max_output_size=info.file_size)


class Diorama:
    """The scene's agents by name, with their tree, from the episode overlay
    [slice_dir]: its folder or its archive `<name>.zip`.
    """

    def __init__(self, slice_dir):
        path = os.path.join(slice_dir, 'scenes', 'ui_diorama.fscene')
        if os.path.exists(path):
            nodes = json.load(open(path))['nodes']
        else:
            archive = os.path.join(slice_dir, os.path.basename(os.path.realpath(slice_dir)) + '.zip')
            nodes = json.loads(_archived(archive, 'scenes/ui_diorama.fscene'))['nodes']
        self.children = {}
        self.parent = {}
        names = {k: v['name'] for k, v in nodes.items()}
        for k, v in nodes.items():
            kids = [names[c] for c in v.get('children', [])]
            self.children[v['name']] = kids
            for c in kids:
                self.parent[c] = v['name']
        # A node whose name has a slash is a mesh of its agent, not an agent.
        self.agents = [n for n in names.values() if '/' not in n]

    def below(self, name):
        """Returns the agents attached under [name], at any depth."""
        out = []
        for c in self.children.get(name, []):
            if '/' not in c:
                out.append(c)
                out.extend(self.below(c))
        return out

    def above(self, name):
        out = []
        while name in self.parent:
            name = self.parent[name]
            out.append(name)
        return out

    def characters(self, n):
        """Returns episode [n]'s characters with what they hold, such as
        Jesse's torch in Ep3. A character is an agent `<Name>_episode<n>` of
        the episode's characters group.
        """
        group = f'ui_diorama_episode{n}Characters'
        out = []
        for a in self.children.get(group, []):
            if a.endswith(f'_episode{n}'):
                out.append(a)
                out.extend(x for x in self.below(a) if not _light(x))
        return out

    def others(self, n):
        """Returns every agent the empty frame hides: all but episode [n]'s
        characters, the groups above them, the cameras, the lights and the
        sky.
        """
        chars = set(self.characters(n))
        keep = set(chars)
        for c in chars:
            keep.update(self.above(c))
        return [
            a for a in self.agents
            if a not in keep and not _light(a) and not a.startswith('cam_')
            and not a.endswith('.scene') and a not in SKY
        ]


def _light(name):
    return name.startswith('light')


def _hide(names, hidden):
    flag = 'true' if hidden else 'false'
    return ' '.join(f'AgentHide("{a}", {flag})' for a in names)


def _colour(names, on):
    flag = 'true' if on else 'false'
    return ' '.join(f'AgentSetProperty("{a}", "Render Color Write", {flag})' for a in names)


def _dof(on):
    """Sets the depth of field of the cameras and the scene. A layer with
    alpha takes none, which would blur the empty parts into its edges.
    """
    flag = 'true' if on else 'false'
    cams = ' '.join(f'AgentSetProperty("{c}", "Depth Of Field Enabled", {flag})' for c in CAMERAS)
    return f'{cams} AgentSetProperty("{SCENE}", "FX DOF Enabled", {flag})'


def route(diorama, n, slice_dir, settle=3.0, fov_scale=1.0, window=(1920, 1080)):
    """Returns the route of episode [n] and its shot times by layer.

    The route boots S1's main menu, opens the diorama, walks the episode
    menu's transitions to the episode, plays its Show and Hold chores and
    waits [settle] seconds for the camera to come to rest. Then it shows the
    layers one after another. [fov_scale] widens the camera's view. The
    frames render at the size of [window].
    """
    at = lambda t: f'GetTotalTime() >= {t:.3f}'
    steps = [(f'SceneIsActive("ui_diorama.scene") and {at(START)}',
              'SceneOpen("ui_diorama.scene", "") ChorePlay("ui_diorama_show.chore") '
              'ChorePlay("ui_diorama_episode1Setup.chore") ChorePlay("ui_diorama_episode1Show.chore")')]
    t = START
    for a in range(1, n):
        b = a + 1
        t += 1.0
        steps.append((at(t), f'ChorePlay("ui_diorama_episode{b}Setup.chore") '
                             f'ChorePlay("ui_diorama_transitionRight.chore") '
                             f'ChorePlay("ui_diorama_transition{a}to{b}.chore")'))
        t += 2.5
        steps.append((at(t), f'ChorePlay("ui_diorama_episode{b}Show.chore")'))
    t += 1.4
    steps.append((at(t), f'ChorePlay("ui_diorama_episode{n}Hold.chore")'))
    t += settle
    if fov_scale != 1.0:
        steps.append((at(t - 1.0), f'AgentSetProperty("cam_ui_diorama_child", "Field of View Scale", {fov_scale})'))
    # The scene's time stops before the first layer, which holds the poses,
    # the camera and the clouds still for all of them.
    steps.append((at(t - 0.5), f'AgentSetProperty("{SCENE}", "Scene Time Scale", 0)'))
    chars, others = diorama.characters(n), diorama.others(n) + list(SKY)
    fx = [a for a in others if a.startswith('fx_')]
    shots = {'full': t + SHOT_AT}
    for name, code in (('still', ''),
                       ('env', _colour(chars, False)),
                       ('bare', _colour(chars, True) + ' ' + _hide(chars, True)),
                       ('chars', ' '.join([_hide(chars, False), _colour(others, False), _hide(fx, True),
                                           _dof(False)])),
                       ('whole', _colour(others, True) + ' ' + _hide(others, True))):
        t += LAYER_TIME
        if code:
            steps.append((at(t), code))
        shots[name] = t + SHOT_AT
    head = {'mcsmRoute': 1, 'slice': slice_dir, 'seed': 1,
            'start': {'kind': 'menu', 'drive': [{'at': a, 'do': d} for a, d in steps]},
            't0': 0.0, 'frame0': 0, 'window': list(window)}
    # A shot at the art's size is written seconds of real time after its
    # frame. The run goes on long enough for the last one.
    until = t + 90.0
    lines = [json.dumps(head)] + ['{"dt": %s, "focus": true}' % STEP] * int((until + 2) / STEP)
    return '\n'.join(lines) + '\n', shots, until
