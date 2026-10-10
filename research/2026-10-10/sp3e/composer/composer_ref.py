"""Reference model of S1's camera Light Composer (LightComposerCommon.lua +
LightComposerCamera.lua + CameraCutDetector.lua), hand-decompiled from the
4-byte-float Lua 5.2 bytecode and checked against GameApp.exe for the engine
calls it uses.  Deterministic and frame-stepped; no game data inside.

Engine facts used (GameApp.exe):
  AgentGetForwardVec(a, true) = rotate((0,0,1), worldQuat)   0x77e400 -> 0x675a00 (v + w*t + q x t, t = 2 q x v)
  AgentIncYRot(a, deg)        = q := q * axisAngle((0,1,0), deg*0.017453292)   0x77de90 (Hamilton product, increment on the right)
  AgentIncRot(a, axis, deg)   = q := q * axisAngle(axis, deg*0.017453292)      0x77e140
  VectorCompare(a, b)         = |a-b|^2 < 1e-8                                 0x723640
  VectorNormalize(v)          = v/|v| if |v|^2 >= 1e-20 else v                 0x722920
  RenderDelay(n)              = gDelay = max(gDelay, n)                        0x72d630
  RenderIsRendering()         = renderEnabled and gDelay <= 0                  0x72cd90
  frame render                : if gDelay > 0: gDelay -= 1; frame NOT rendered 0x655a90
  GetAverageFrameTime()       = mean of the non-zero entries of a 64-slot ring of frame dt  0x74eb40 / 0x5ab377
  CameraGetFOV(c)             = camera.fov * camera.fovScale                  0x7729c0

usage: python3 -I composer_ref.py [<slice>/json/scene/<scene>.scene.json]
       (runs the self-checks; with a scene JSON also prints rig-yaw test vectors for its lightrig_rig)
"""
import math

# --------------------------------------------------------------- math (exe)
DEG2RAD = 0.01745329238474369   # float32 constant at 0xc33c6c


def qmul(a, b):  # Hamilton product a*b, (x, y, z, w)
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by,
            aw * by + ay * bw + az * bx - ax * bz,
            aw * bz + az * bw + ax * by - ay * bx,
            aw * bw - ax * bx - ay * by - az * bz)


def qaxis(axis, deg):
    h = deg * DEG2RAD * 0.5
    s = math.sin(h)
    x, y, z, w = axis[0] * s, axis[1] * s, axis[2] * s, math.cos(h)
    n2 = x * x + y * y + z * z + w * w
    if n2 - 1e-20 >= 0:
        k = 1 / math.sqrt(n2)
        return (x * k, y * k, z * k, w * k)
    return (0.0, 0.0, 0.0, 1.0)


def qrot(q, v):  # 0x675a00
    qx, qy, qz, qw = q
    tx = 2 * (qy * v[2] - qz * v[1])
    ty = 2 * (qz * v[0] - qx * v[2])
    tz = 2 * (qx * v[1] - qy * v[0])
    return (v[0] + qw * tx + (qy * tz - qz * ty),
            v[1] + qw * ty + (qz * tx - qx * tz),
            v[2] + qw * tz + (qx * ty - qy * tx))


def forward(q):
    return qrot(q, (0.0, 0.0, 1.0))


def vnorm(v):
    n2 = v[0] ** 2 + v[1] ** 2 + v[2] ** 2
    if n2 - 1e-20 >= 0:
        n = math.sqrt(n2)
        return (v[0] / n, v[1] / n, v[2] / n)
    return v


def vdot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def vcross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def clamp(x, lo, hi):
    return lo if x < lo else hi if x > hi else x


# --------------------------------------------------------------- state
class Camera:
    def __init__(self, name, pos, quat, fov):
        self.name, self.pos, self.quat, self.fov = name, pos, quat, fov   # world space; fov = FOV*scale (deg)
        self.light_compose_on = None   # value of "CamLightComposer - Light Compose On" if the camera has the key


class Rig:
    """lightrig_rig: agent with parent camLightComposer_rig.prop."""
    def __init__(self, pos, quat, key_clamp=60.0, fill_clamp=80.0, cut_speed=150.0):
        self.pos, self.quat = pos, quat
        self.key_clamp, self.fill_clamp, self.cut_speed = key_clamp, fill_clamp, cut_speed


class Composer:
    def __init__(self, rig, on_by_default=True, cut_detection_speed=25.0, tool_build=False, editor_mode=False):
        self.rig = rig
        self.on_by_default = on_by_default            # camLightComposer_settings.prop
        self.cut_detection_speed = cut_detection_speed  # prefs "Camera Cut Detection Speed" (project_settings.prop = 25)
        self.tool_build, self.editor_mode = tool_build, editor_mode
        # CameraCutDetector.lua upvalues
        self.cd_cur = None; self.cd_last_pos = self.cd_last_fvec = self.cd_last_fov = None
        self.cd_pending = None                 # mCachedCameraThread: camera waiting for RenderIsRendering
        self.last_cut_speed = 9999999.0        # mLastCutDetectVelocity initial value
        self.cd_scene_registered = False       # AddCameraActivateCallbacks ran
        # LightComposerCommon.lua upvalues
        self.lc_cur = None; self.on = False
        # LightComposerCamera.lua upvalues
        self.last_adjusted = None; self.pre_adjust = None
        # engine
        self.render_delay = 0
        self.dt_ring = []
        self.log = []

    # ---- engine glue
    def avg_frame_time(self):
        nz = [d for d in self.dt_ring[-64:] if d > 0]
        return sum(nz) / len(nz) if nz else 0.0

    # ---- CameraCutDetector.lua
    def check_for_cut(self, cam, speed_thresh):          # main/8, lines 137-165
        if cam is None or self.cd_last_pos is None or self.cd_last_fov is None:
            return False
        d = math.dist(self.cd_last_pos, cam.pos)
        speed = d / self.avg_frame_time()
        if speed_thresh <= speed:
            self.last_cut_speed = speed
            return True
        ang = math.degrees(math.acos(clamp(vdot(forward(cam.quat), self.cd_last_fvec), -1.0, 1.0)))
        if cam.fov / 2 + self.cd_last_fov / 2 < ang:
            self.last_cut_speed = 999999.0
            return True
        return False

    def cd_update_camera(self, cam):                     # main/5
        if self.cd_cur is not None and cam is self.cd_cur:
            self.cd_last_pos, self.cd_last_fvec, self.cd_last_fov = cam.pos, forward(cam.quat), cam.fov

    def on_camera_activate(self, cam, cached=False):     # main/20, CutDetectorInternal_OnCameraActivate
        self.cd_pending = None                           # ThreadKill
        if cam is self.cd_cur:
            return
        if not cached:
            self.render_delay = max(self.render_delay, 4)  # RenderDelay(4)
            self.cd_pending = cam                        # ThreadStart(CacheCamera) waits for RenderIsRendering()
            return
        cut = True
        if self.cd_cur is not None:                      # and Callback_OnCameraCut:Exists()
            cut = self.check_for_cut(cam, self.cut_detection_speed)
        self.cd_cur = cam
        self.lc_on_cut(cam, cut)                         # Callback_OnCameraCut:Run(mCurCamera, cut)
        self.cd_update_camera(cam)

    def resume_threads(self):                            # CacheCamera thread (main/13)
        if self.cd_pending is not None and self.render_delay <= 0:
            cam, self.cd_pending = self.cd_pending, None
            self.on_camera_activate(cam, cached=True)

    def post_update(self, scene_camera):                 # Callback_OnPostUpdate
        if not self.cd_scene_registered:                 # AddCameraActivateCallbacks (once, after scene open finished)
            self.cd_scene_registered = True
            self.on_camera_activate(scene_camera)
            return
        if self.cd_cur is not None and self.cd_pending is None:   # CutDetector_DetectionCallback, main/9
            cut = self.check_for_cut(self.cd_cur, self.cut_detection_speed)
            self.cd_update_camera(self.cd_cur)
            if cut:
                self.lc_on_cut(self.cd_cur, True)

    def render(self):                                    # 0x655a90; returns True if the frame is drawn
        if self.render_delay > 0:
            self.render_delay -= 1
            return False
        return True

    # ---- LightComposerCommon.lua
    def composing_on(self):                              # main/1
        c = self.lc_cur
        if c is None:
            return False
        if self.on_by_default and c.light_compose_on is None:
            return True
        return c.light_compose_on is True

    def update_all_rigs(self):                           # main/14
        if self.rig.cut_speed <= self.last_cut_speed:
            self.cam_update_rig(self.lc_cur)

    def start(self):                                     # main/3
        if self.on:
            return
        self.update_all_rigs()
        self.on = True

    def stop(self):                                      # main/4
        if not self.on:
            return
        self.on = False
        self.cam_stop_composing()

    def lc_on_cut(self, cam, cut):                       # main/6, OnCutCallback
        if cam is not self.lc_cur:
            if self.lc_cur is not None:
                self.stop()
            self.lc_cur = cam
            if not self.on and self.composing_on():
                self.start()
        if cut and self.on:
            self.update_all_rigs()

    # ---- LightComposerCamera.lua
    def cam_stop_composing(self):                        # main/6
        r = self.rig
        if self.last_adjusted is not None and self.qcompare(self.last_adjusted, r.quat):
            r.quat = self.pre_adjust
        self.last_adjusted = None
        # UpdateLights(): only touches ^lightrig_rig / ^lightrig_nav pattern lights (none in the treehouse)

    @staticmethod
    def qcompare(a, b):   # stands in for VectorCompare(AgentGetRot) on Euler angles
        return sum((x - y) ** 2 for x, y in zip(a, b)) < 1e-8

    def cam_update_rig(self, cam):                       # main/5, lines 282-364
        r = self.rig
        if self.last_adjusted is not None and self.qcompare(self.last_adjusted, r.quat):
            r.quat = self.pre_adjust
            self.last_adjusted = None
        r.pos = cam.pos                                  # AgentSetWorldPos(rig, AgentGetWorldPos(camera))
        cf = forward(cam.quat); cxz = vnorm((cf[0], 0.0, cf[2]))
        rf = forward(r.quat); rxz = vnorm((rf[0], 0.0, rf[2]))
        dot = clamp(vdot(cxz, rxz), -1.0, 1.0)
        angle = math.acos(abs(dot))
        facing_fill = dot < 0.0
        thresh = math.radians(r.fill_clamp if facing_fill else r.key_clamp)
        if not (thresh < angle):
            self.log.append(("rig", cam.name, "pos", r.pos, "no-rotate", math.degrees(angle)))
            return
        self.pre_adjust = r.quat
        amount = math.degrees(thresh - angle)            # negative
        positive = vcross(cxz, rxz)[1] > 0.0
        if (positive and not facing_fill) or ((not positive) and facing_fill):
            r.quat = qmul(r.quat, qaxis((0, 1, 0), amount))
        else:
            r.quat = qmul(r.quat, qaxis((0, 1, 0), -amount))
        if not self.tool_build:
            r.quat = qmul(r.quat, qaxis((1, 0, 0), 0.0012344999704509974))
        if not self.editor_mode:
            r.quat = qmul(r.quat, qaxis((0, 0, 1), 0.0012344999704509974))
        self.last_adjusted = r.quat
        self.log.append(("rig", cam.name, "pos", r.pos, "rotated", math.degrees(angle), amount))


def yaw_of(q):
    f = forward(q)
    return math.degrees(math.atan2(f[0], f[2]))


def yaw_quat(deg):
    return qaxis((0, 1, 0), deg)


# --------------------------------------------------------------- self-checks
def _selfcheck():
    # 1) clamp lands exactly on the threshold, both sides, both signs
    for key, fill in ((60.0, 80.0), (110.0, 80.0)):
        for rig_yaw in (0.0, 123.0, -47.0):
            for cam_yaw in range(-180, 180, 5):
                r = Rig((0, 0, 0), yaw_quat(rig_yaw), key, fill)
                c = Composer(r)
                cam = Camera("c", (0, 0, 0), yaw_quat(cam_yaw), 45.0)
                c.cam_update_rig(cam)
                d = (yaw_of(r.quat) - cam_yaw + 180.0) % 360.0 - 180.0
                ang = abs(d) if abs(d) <= 90 else 180 - abs(d)
                lim = key if abs(d) <= 90 else fill
                assert ang <= min(lim, 90) + 1e-3, (key, fill, rig_yaw, cam_yaw, d)
                d0 = (rig_yaw - cam_yaw + 180.0) % 360.0 - 180.0
                a0 = abs(d0) if abs(d0) <= 90 else 180 - abs(d0)
                l0 = key if abs(d0) <= 90 else fill
                if a0 > l0:   # was rotated: the minimal rotation brings it exactly to the limit
                    assert abs(ang - l0) < 1e-3, (rig_yaw, cam_yaw, ang, l0)
                else:
                    assert abs(d - d0) < 1e-6
    print("self-check: clamp lands on the limit with the minimal yaw change: OK")


def _scene_rig(scene_json):
    """Reads lightrig_rig's authored rotation and clamp overrides from a slice's typed-JSON scene."""
    import json, os, sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from sym import crc64
    k_key = f"{crc64('CamLightComposer - Key Clamp Angle Degrees'):016x}"
    k_fill = f"{crc64('CamLightComposer - Fill Clamp Angle Degrees'):016x}"
    k_cut = f"{crc64('CamLightComposer - Cam Cut Detection Velocity Units/Second'):016x}"
    d = json.load(open(scene_json))
    for a in d["root"]["$extra"]["agents"]:
        if a["mAgentName"] != "lightrig_rig":
            continue
        vals = {"key": 60.0, "fill": 80.0, "cut": 150.0}   # camLightComposer_rig.prop defaults (main/1 of LightComposerCamera.lua)
        q = None
        for p in a["mAgentSceneProps"]["props"]:
            s = p["key"]["$sym"]
            if s == k_key: vals["key"] = p["value"]
            if s == k_fill: vals["fill"] = p["value"]
            if s == k_cut: vals["cut"] = p["value"]
            if p["key"].get("name") == "Scene: Location Info":
                q = tuple(p["value"]["mInitialLocalTransform"]["mRot"])
        return q, vals
    raise SystemExit("no lightrig_rig in " + scene_json)


def _treehouse_vectors(scene_json):
    q, vals = _scene_rig(scene_json)
    print("rig authored yaw = %.4f deg, clamps %s" % (yaw_of(q), vals))
    print("cam_yaw -> rig_yaw after UpdateRig")
    for cam_yaw in (-170.0, 0.0, 20.0, 23.5, 25.0, 28.0, 32.9, 40.0, 90.0, 200.0, 215.0, 220.0, 224.0):
        r = Rig((0, 0, 0), q, vals["key"], vals["fill"], vals["cut"])
        c = Composer(r)
        c.cam_update_rig(Camera("c", (1.0, 2.0, 3.0), yaw_quat(cam_yaw), 45.0))
        print("  %8.2f -> %8.4f" % (cam_yaw, yaw_of(r.quat)))


if __name__ == "__main__":
    import sys
    _selfcheck()
    if len(sys.argv) > 1:   # e.g. .../slices/adv_forestTreehouse/json/scene/adv_forestTreehouse.scene.json
        _treehouse_vectors(sys.argv[1])
