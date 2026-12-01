"""The episode menu's 3D scene of S1, ui_diorama, read for the episode art.

The scene holds the eight episodes' sets side by side, each under its group
`ui_diorama_episode<n>`, with its characters under `…Characters` and its
set under `…Env` [SRC ui_diorama.scene]. The episode menu walks from one set
to the next with the scene's transition chores [SRC Menu_EpisodeSelect.lua].
"""
import json

# The layer frames of a run, in the order the route shows them: everything,
# the characters drawn black, the characters drawn four times as bright,
# everything again, the sky alone, the characters alone over the sky.
LAYERS = ('full', 'dark', 'bright', 'again', 'empty', 'solo')

# The scene's sky, which the empty and solo frames keep as a plain light
# background.
SKY = ('obj_skydomeMC',)

# The game time of the first step, after the menu's boot and the scene's
# load. A step waits for the scene as well.
START = 8.0

# The frame's game time.
STEP = 0.033333

# Seconds each layer shows and the time into it of its shot. The replay runs
# ahead of real time and may tick several frames at once, and the picture
# lags its tick by a frame or two.
LAYER_TIME = 1.0
SHOT_AT = 0.6


class Diorama:
    """The scene's agents by name, with their tree."""

    def __init__(self, fscene):
        nodes = json.load(open(fscene))['nodes']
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


def _diffuse(names, v):
    return ' '.join(f'AgentSetProperty("{a}", "Render Diffuse Color", Color({v}, {v}, {v}, 1))' for a in names)


def route(diorama, n, slice_dir, settle=3.0, fov_scale=1.0):
    """Returns the route of episode [n] and its shot times by layer.

    The route boots S1's main menu, opens the diorama, walks the episode
    menu's transitions to the episode, plays its Show and Hold chores and
    waits [settle] seconds for the camera to come to rest. Then it shows the
    layers one after another. [fov_scale] widens the camera's view.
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
    chars, others = diorama.characters(n), diorama.others(n)
    shots = {'full': t + SHOT_AT}
    # The dark frame differs from the full one exactly where a character
    # shows, both with the same light, shadows and props in front. The full
    # frame again shows what still moves.
    for name, code in (('dark', _diffuse(chars, 0)),
                       ('bright', _diffuse(chars, 4)),
                       ('again', _diffuse(chars, 1)),
                       ('empty', _hide(chars + others, True)),
                       ('solo', _hide(chars, False))):
        t += LAYER_TIME
        steps.append((at(t), code))
        shots[name] = t + SHOT_AT
    head = {'mcsmRoute': 1, 'slice': slice_dir, 'seed': 1,
            'start': {'kind': 'menu', 'drive': [{'at': a, 'do': d} for a, d in steps]},
            't0': 0.0, 'frame0': 0, 'window': [1920, 1080]}
    # A shot at twice the size is written seconds of real time after its
    # frame. The run goes on long enough for the last one.
    until = t + 90.0
    lines = [json.dumps(head)] + ['{"dt": %s, "focus": true}' % STEP] * int((until + 2) / STEP)
    return '\n'.join(lines) + '\n', shots, until
