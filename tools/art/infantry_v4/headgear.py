"""Hats, helmets and plumes of the line. All ride the "helm" frame, which sits high and tipped back."""

from math import cos, pi, sin, tau

import numpy as np
from mathutils import Vector as V

from clay import ball, box, grid_faces, join, loft, mirrored, slab, spline, tube

CROWN = [(0, 0.008, 0.215, 0.156, 0.170), (0, 0.008, 0.285, 0.153, 0.166), (0, 0.010, 0.345, 0.118, 0.130),
         (0, 0.012, 0.386, 0.058, 0.066), (0, 0.012, 0.402, 0.008, 0.008)]


def oval(rx, ry, z, y=0.008, n=40):
    return [(rx * cos(a), y + ry * sin(a), z) for a in np.linspace(0, tau, n)]


def band(s, z=0.226, rx=0.162, ry=0.176, r=0.013, paint="trim", name="Brow band"):
    s.add("helm", name, tube(oval(rx, ry, z), [r], n=8, rows=80), paint)


def skullcap(s, paint="steel"):
    """The cheapest iron there is: a riveted bowl with a nose bar."""
    s.add("helm", "Skull plate", loft(CROWN), paint)
    band(s)
    s.add("helm", "Spine", tube([(0, -0.165, 0.235), (0, -0.108, 0.345), (0, 0.012, 0.408), (0, 0.125, 0.345), (0, 0.180, 0.235)],
                                [0.012, 0.014, 0.012]), "trim")
    s.add("helm", "Nose bar", box((0, -0.182, 0.185), (0.030, 0.014, 0.090), (6, 0, 0)), paint, bevel=0.004)


def felt_cap(s, paint="cloth", turn_up="cloth2"):
    """A soft cap that has slid to one side, with a rolled brim."""
    s.add("head", "Fringe", ball((0, -0.050, 0.235), (0.126, 0.100, 0.060)), "hair")
    s.add("helm", "Cap", loft([(0, 0.010, 0.215, 0.150, 0.164), (0.010, 0.012, 0.290, 0.168, 0.176), (0.040, 0.030, 0.350, 0.130, 0.140),
                               (0.075, 0.060, 0.385, 0.050, 0.060), (0.085, 0.070, 0.390, 0.006, 0.006)],
                              lambda t, a: 1 + 0.03 * sin(5 * a + 9 * t)), paint, sharp=0)
    s.add("helm", "Turn-up", tube(oval(0.158, 0.172, 0.222), [0.030], lambda t, a: 1 + 0.10 * sin(40 * t + 2 * a), n=12, rows=80),
          turn_up, sharp=0)


def morion(s, paint="steel", comb=0.075):
    """Spanish helmet: a high comb and a brim that sweeps up into two points."""
    s.add("helm", "Skull plate", loft(CROWN), paint)
    pts, faces = loft([(0, 0.006, 0.236, 0.154, 0.168), (0, 0.004, 0.222, 0.192, 0.230), (0, 0.000, 0.206, 0.212, 0.292)], caps=False,
                      rows=9, n=64)
    swept = []
    for x, y, z in pts:
        far = max(0.0, abs(y) - 0.15) / 0.14
        swept.append((x * (1 - 0.30 * min(1, far) ** 2), y, z + 0.085 * far**1.6 - 0.10 * max(0.0, abs(x) - 0.14)))
    s.add("helm", "Brim", (swept, faces), paint, solid=0.012)
    s.add("helm", "Rolled rim", tube(swept[-64:] + swept[-64:-63], [0.012], n=8, rows=128), "trim")
    fin = [(-0.150, 0.270), (-0.120, 0.360), (-0.050, 0.395 + comb * 0.8), (0.030, 0.400 + comb), (0.110, 0.370 + comb * 0.6), (0.172, 0.270)]
    s.add("helm", "Comb", tube([(0, y, z) for y, z in fin], [0.013, 0.020, 0.024, 0.024, 0.020, 0.013]), "trim")
    wall = slab([(y, z - 0.004) for y, z in fin] + [(0.0, 0.300)], 0.018)
    s.add("helm", "Comb wall", ([(y, x, z) for x, y, z in wall[0]], [tuple(reversed(f)) for f in wall[1]]), paint)
    s.add("helm", "Cheek straps", mirrored(tube([(0.146, -0.01, 0.22), (0.132, -0.040, 0.10), (0.05, -0.112, 0.018)], [0.013, 0.011])), "belt")


def sallet(s, paint="plate"):
    """Close-fitting helmet with a long tail, worn over a steel collar."""
    s.add("helm", "Skull plate", loft([(0, 0.010, 0.200, 0.158, 0.174)] + CROWN[1:]), paint)
    s.add("helm", "Tail plate", loft([(0, 0.010, 0.235, 0.160, 0.176), (0, 0.030, 0.140, 0.172, 0.186), (0, 0.075, 0.075, 0.186, 0.226)],
                                     arc=(-24, 204), rows=14), paint, solid=0.012)
    s.add("helm", "Peak", loft([(0, -0.010, 0.246, 0.157, 0.166), (0, -0.030, 0.222, 0.170, 0.190)], arc=(-160, -20), rows=5), paint, solid=0.012)
    band(s, 0.252)
    s.add("helm", "Spine", tube([(0, -0.160, 0.262), (0, -0.108, 0.350), (0, 0.012, 0.412), (0, 0.126, 0.352), (0, 0.186, 0.240)],
                                [0.011, 0.017, 0.013]), "trim")


def coif(s, paint="mail", cap=None):
    """A mail hood that leaves the face open and falls over the collar."""
    s.add("helm", "Coif", loft([(0, 0.004, -0.050, 0.152, 0.150), (0, 0.008, 0.060, 0.150, 0.160), (0, 0.010, 0.170, 0.156, 0.166),
                                (0, 0.010, 0.250, 0.152, 0.164)], arc=(-46, 226), n=60, rows=20), paint, solid=0.014)
    s.add("helm", "Coif top", loft([(0, 0.010, 0.232, 0.158, 0.172), (0, 0.010, 0.290, 0.148, 0.160), (0, 0.012, 0.345, 0.104, 0.116),
                                    (0, 0.012, 0.372, 0.030, 0.034), (0, 0.012, 0.376, 0.004, 0.004)]), paint)
    aventail(s, paint)
    if cap:
        s.add("helm", "Leather cap", loft([(0, 0.006, 0.232, 0.166, 0.182), (0, 0.006, 0.300, 0.156, 0.170), (0, 0.010, 0.358, 0.108, 0.120),
                                           (0, 0.012, 0.390, 0.030, 0.034), (0, 0.012, 0.394, 0.004, 0.004)]), cap)
        s.add("helm", "Cap peak", loft([(0, -0.012, 0.250, 0.158, 0.168), (0, -0.044, 0.222, 0.166, 0.208)], arc=(-155, -25), rows=5), cap,
              solid=0.012)
        band(s, 0.238, 0.170, 0.186, 0.011)


def aventail(s, paint="mail", low=0.300, wide=0.268):
    """Mail over the collar and the tops of the shoulders."""
    s.add("chest", "Aventail", loft([(0, 0.000, low, wide, 0.226), (0, 0.004, 0.395, 0.268, 0.206), (0, 0.004, 0.460, 0.205, 0.172),
                                     (0, 0.000, 0.520, 0.152, 0.150)], lambda t, a: 1 + 0.018 * (1 - t) * sin(11 * a), rows=22, caps=False),
          paint, solid=0.014)


def kerchief(s, paint="cream"):
    """A linen coif tied under the chin and a wide collar: the field surgeon."""
    s.add("head", "Fringe", ball((0, -0.092, 0.250), (0.090, 0.050, 0.034)), "hair")
    s.add("helm", "Coif", loft([(0, 0.012, 0.030, 0.128, 0.140), (0, 0.014, 0.130, 0.152, 0.162), (0, 0.014, 0.235, 0.158, 0.168)],
                               lambda t, a: 1 + 0.012 * sin(16 * a), arc=(-42, 222), rows=16), paint, solid=0.014)
    s.add("helm", "Coif top", loft([(0, 0.010, 0.222, 0.164, 0.178), (0, 0.012, 0.300, 0.152, 0.166), (0, 0.020, 0.350, 0.100, 0.112),
                                    (0, 0.024, 0.372, 0.030, 0.034), (0, 0.024, 0.375, 0.004, 0.004)],
                                   lambda t, a: 1 + 0.018 * sin(12 * a) * (1 - t)), paint)
    s.add("helm", "Knot", join(ball((0, 0.190, 0.150), 0.036), tube([(0, 0.200, 0.140), (0.030, 0.235, 0.020), (0.045, 0.225, -0.070)],
                                                                    [0.022, 0.030, 0.012], flat=0.5),
                               tube([(0, 0.200, 0.140), (-0.030, 0.230, 0.050), (-0.050, 0.225, -0.030)], [0.022, 0.028, 0.012], flat=0.5)), paint)


def head_wrap(s, paint="cloth"):
    """A long scarf wound round the head, its end over the shoulder."""
    s.add("helm", "Wrap top", loft(CROWN[:1] + [(0, 0.010, 0.300, 0.150, 0.162), (0, 0.012, 0.352, 0.096, 0.108), (0, 0.012, 0.374, 0.006, 0.006)]),
          "cloth2")
    turns = [oval(0.160, 0.172, 0.226, 0.008), oval(0.164, 0.178, 0.262, 0.016), oval(0.142, 0.156, 0.306, 0.018)]
    for i, path in enumerate(turns):
        tilt = [(x, y, z + 0.030 * sin(2.1 * i + 1) * x / 0.16) for x, y, z in path]
        s.add("helm", f"Wrap {i}", tube(tilt, [0.034], lambda t, a: 1 + 0.12 * sin(3 * a + 30 * t), n=14, rows=80), paint, sharp=0)
    s.add("helm", "Wrap end", tube([(0.10, 0.140, 0.230), (0.14, 0.205, 0.120), (0.13, 0.235, -0.030), (0.11, 0.240, -0.150)],
                                   [0.030, 0.044, 0.050, 0.030], lambda t, a: 1 + 0.10 * sin(4 * a + 6 * t), flat=0.45), paint)
    scarf = [(0.200 * cos(a), 0.196 * sin(a) - 0.010, 0.486 + 0.030 * sin(a)) for a in np.linspace(0, tau, 30)]
    s.add("chest", "Neck scarf", tube(scarf, [0.040], lambda t, a: 1 + 0.16 * sin(3 * a + 34 * t), rows=90), paint)


def plume(s, root=(0, 0.150, 0.330), paint="feather", size=1.0, frame="helm", lean=0.0, name="Plume"):
    """One full ostrich feather that rises, bends back and droops."""
    x, y, z = root
    path = [(x, y, z), (x + lean * 0.3, y + 0.045 * size, z + 0.120 * size), (x + lean * 0.7, y + 0.150 * size, z + 0.155 * size),
            (x + lean, y + 0.245 * size, z + 0.080 * size), (x + lean, y + 0.265 * size, z - 0.040 * size)]
    s.add(frame, name, tube(path, [0.014, 0.050 * size, 0.074 * size, 0.066 * size, 0.018],
                            lambda t, a: 1 + 0.16 * abs(sin(24 * t + 1.5 * cos(a))) - 0.08, n=22, rows=48), paint, sharp=0)


def bonnet(s, paint="cloth", under="cloth2", feather="feather"):
    """The wide slashed bonnet of a mercenary, with a feather down its back."""
    s.add("head", "Hair", join(ball((0, 0.030, 0.200), (0.142, 0.140, 0.110)), ball((0, 0.090, 0.110), (0.130, 0.080, 0.100))), "hair")
    n = 72
    pts, faces = loft([(0, 0.000, 0.232, 0.140, 0.154), (0, 0.000, 0.236, 0.236, 0.250), (0, 0.004, 0.262, 0.250, 0.264),
                       (0, 0.010, 0.292, 0.170, 0.184)], lambda t, a: 1 + 0.030 * cos(12 * a) * sin(pi * t), n=n, rows=14, caps=False)
    tipped = [(x, y, z + 0.16 * x) for x, y, z in pts]
    s.add("helm", "Bonnet brim", (tipped, faces), under, sharp=0)
    s.add("helm", "Brim edge", tube([(0.250 * cos(a), 0.003 + 0.264 * sin(a), 0.256 + 0.040 * cos(a)) for a in np.linspace(0, tau, 48)],
                                    [0.012], n=8, rows=96), "trim")
    s.add("helm", "Bonnet crown", loft([(0, 0.010, 0.270, 0.176, 0.188), (0.004, 0.012, 0.330, 0.170, 0.180), (0.010, 0.016, 0.372, 0.100, 0.110),
                                        (0.012, 0.018, 0.384, 0.006, 0.006)], lambda t, a: 1 + 0.040 * cos(9 * a) * (1 - t)), paint, sharp=0)
    s.add("helm", "Hat badge", ball((0.120, -0.150, 0.300), 0.026), "trim")
    plume(s, (0.110, -0.050, 0.310), feather, 1.12, lean=0.05)


def straw_hat(s):
    """Wide, sagging and yellow: nobody mistakes the levy for soldiers."""
    s.add("head", "Fringe", ball((0, -0.030, 0.225), (0.134, 0.122, 0.060)), "hair")

    def sag(t, a):
        return 1 + 0.045 * t * sin(3 * a + 0.6) + 0.012 * sin(31 * a) * t
    s.add("helm", "Straw crown", loft([(0, 0.008, 0.226, 0.152, 0.164), (0, 0.010, 0.300, 0.140, 0.150), (0, 0.012, 0.350, 0.110, 0.120),
                                       (0, 0.012, 0.366, 0.050, 0.056), (0, 0.012, 0.368, 0.006, 0.006)]), "straw", sharp=0)
    s.add("helm", "Straw brim", loft([(0, 0.006, 0.246, 0.150, 0.162), (0, 0.004, 0.230, 0.220, 0.232), (0, 0.002, 0.196, 0.282, 0.292)], sag, caps=False, rows=12, n=72),
          "straw", solid=0.012, sharp=0)
    s.add("helm", "Straw rings", join(*(tube(oval(r, r + 0.010, z, 0.004), [0.007], n=6, rows=72) for r, z in ((0.195, 0.244), (0.235, 0.230), (0.270, 0.212)))), "straw")
    s.add("helm", "Hat ribbon", tube(oval(0.154, 0.166, 0.256), [0.017], n=10, rows=72), "cloth2")


def neckerchief(s, paint="cloth2"):
    ring = [(0.170 * cos(a), 0.166 * sin(a) - 0.008, 0.478 + 0.030 * sin(a)) for a in np.linspace(0, tau, 30)]
    s.add("chest", "Neckerchief", tube(ring, [0.030], lambda t, a: 1 + 0.16 * sin(3 * a + 30 * t), rows=80), paint, sharp=0)
    s.add("chest", "Neckerchief ends", mirrored(tube([(0.012, -0.176, 0.440), (0.040, -0.215, 0.360), (0.050, -0.232, 0.300)], [0.022, 0.032, 0.010], flat=0.5)), paint)


def mail_drape(s):
    """Mail that hangs from the rim of a cap round the back and the cheeks."""
    s.add("helm", "Drape", loft([(0, 0.020, -0.050, 0.176, 0.176), (0, 0.014, 0.090, 0.160, 0.172), (0, 0.010, 0.220, 0.158, 0.172)],
                                lambda t, a: 1 + 0.020 * (1 - t) * sin(12 * a), arc=(-38, 218), n=60, rows=18), "mail", solid=0.012)


def slouch(s):
    """A broad felt hat, one side pinned up with a feather."""
    s.add("head", "Hair", join(ball((0, 0.040, 0.170), (0.140, 0.126, 0.110)), ball((0, 0.090, 0.070), (0.120, 0.070, 0.080))), "hair")
    pts, faces = loft([(0, 0.006, 0.244, 0.150, 0.164), (0, 0.004, 0.238, 0.205, 0.220), (0, 0.002, 0.222, 0.262, 0.276)],
                      lambda t, a: 1 + 0.025 * t * sin(3 * a), caps=False, rows=12, n=72)
    pinned = [(x if x < 0.15 else 0.15 + (x - 0.15) * 0.45, y, z + 1.05 * max(0.0, x - 0.15) - 0.10 * max(0.0, -x - 0.15)) for x, y, z in pts]
    s.add("helm", "Felt brim", (pinned, faces), "felt", solid=0.013, sharp=0)
    s.add("helm", "Felt crown", loft([(0, 0.008, 0.230, 0.154, 0.168), (0, 0.010, 0.300, 0.146, 0.158), (0, 0.012, 0.366, 0.124, 0.134),
                                      (0, 0.012, 0.392, 0.070, 0.080), (0, 0.012, 0.388, 0.006, 0.006)]), "felt", sharp=0)
    s.add("helm", "Hat band", tube(oval(0.156, 0.170, 0.266), [0.018], n=10, rows=72), "cloth2")
    s.add("helm", "Hat pin", ball((0.160, -0.060, 0.300), 0.024), "trim")
    plume(s, (0.150, 0.000, 0.300), "feather", 0.85, lean=0.0)


def horns(s):
    s.add("helm", "Horns", mirrored(tube([(0.120, 0.010, 0.290), (0.215, 0.010, 0.305), (0.285, 0.0, 0.375), (0.280, -0.010, 0.480)],
                                         [0.046, 0.042, 0.028, 0.004], lambda t, a: 1 + 0.05 * sin(40 * t))), "horn")
    s.add("helm", "Horn sockets", mirrored(tube([(0.110, 0.010, 0.288), (0.160, 0.010, 0.293)], [0.055, 0.052], n=16, rows=4)), "trim")
