"""Independent response checks and Python / browser / Node parity."""
import json
from math import cos, exp, sin, sqrt, tau
from pathlib import Path
import subprocess
import unittest

if __package__:
    from .petanim.second_order import filter_track
else:
    from petanim.second_order import filter_track


JS = Path(__file__).with_name("petanim") / "second_order.js"


def unit_step(t, f, z, r):
    """Closed-form response with initial displacement -1 and velocity r*z*omega."""
    h = tau*f*t
    if z == 1:
        return 1 + ((r-1)*h - 1)*exp(-h)
    if z < 1:
        k = sqrt(1-z*z)
        return 1 + exp(-z*h)*(-cos(k*h) + z*(r-1)*sin(k*h)/k)
    k = sqrt(z*z-1)
    slow = (r*z-z-k)/(2*k)
    return 1 + slow*exp((k-z)*h) - (1+slow)*exp((-k-z)*h)


class SecondOrder(unittest.TestCase):
    def assertTrack(self, actual, expected, tol=1e-10):
        self.assertEqual(len(actual), len(expected))
        for i, (a, b) in enumerate(zip(actual, expected)):
            self.assertAlmostEqual(a, b, delta=tol, msg=f"sample {i}: {a} != {b}")

    def test_exact_step(self):
        for fps, f, z, r in ((60, 3.5, .45, -.8), (30, 1.2, 1, 0),
                             (24, 2, .5, .5), (30, 1.7, 2, 1), (1, 12, 3, -3)):
            with self.subTest(z=z):
                out = filter_track([0] + [1]*48, fps, f, z, r, loop=False)
                self.assertTrack(out, [unit_step(i/fps, f, z, r) for i in range(49)])

    def test_gestures(self):
        spring = filter_track([0] + [1]*60, 60, 3.5, .45, -.8, loop=False)
        self.assertLess(spring[1], 0)
        self.assertGreater(max(spring), 1.2)
        quiet = filter_track([-1, 1]*15, 30, 1.2, 1, 0)
        self.assertLess(max(map(abs, quiet)), .002)
        wave = [sin(tau*i/30) for i in range(30)]
        delayed = filter_track(wave, 30, 2, .5, .5)
        self.assertLess(delayed[0], 0)
        self.assertGreater(delayed.index(max(delayed)), wave.index(max(wave)))

    def test_periodic_state_and_winding(self):
        samples = [4, -3, -1, 19, 2, 2, .07]
        # A cold-started short loop at the slowest decay is far from steady.
        for params in ((240, .25, .05, -3), (30, 3.5, .45, -.8), (24, 7, 3, 2)):
            out = filter_track(samples, *params)
            self.assertTrack(filter_track(samples*4, *params), out*4)
            shifted = filter_track(samples[2:]+samples[:2], *params)
            self.assertTrack(shifted, out[2:]+out[:2])
            self.assertAlmostEqual(sum(out), sum(samples), places=8)
        params = (30, 2, .5, .5)
        for loop in (True, False):
            cross = filter_track([178, -179, 179, -178], *params, loop=loop, angles=True)
            self.assertTrack(cross, filter_track([178, 181, 179, 182], *params, loop=loop))
        spin = filter_track([0, 90, 180, -90], *params, angles=True)
        self.assertTrack([v-u for u, v in zip(spin, spin[1:])], [90]*3)

    def test_constant_near_critical_and_invalid(self):
        for z in (.05, 1-1e-12, 1, 1+1e-12, 3):
            self.assertEqual(filter_track([13.75]*17, 240, .25, z, 3), [13.75]*17)
            self.assertEqual(filter_track([3], 1, 12, z, -3), [3.])
        values = [2, 3, -15, 21, 0]
        ref = filter_track(values, 30, 2, 1, -.2)
        for z in (1-1e-12, 1+1e-12):
            self.assertTrack(filter_track(values, 30, 2, z, -.2), ref)
        for i, invalid in enumerate((([], [None], [float("inf")], [float("nan")]),
                                     (0, 241), (.249, 12.01), (0, 3.1), (-4, 4))):
            for x in invalid:
                args = [[1], 30, 2, 1, 0]
                args[i] = x
                with self.subTest(args=args), self.assertRaises(ValueError):
                    filter_track(*args)

    def test_javascript_parity(self):
        cases, reference = [], []
        tracks = (([0, 2, 40, -3, -3, 2.3, 2.2, 11], False), ([179, -179, 180, 0], True),
                  ([0, 90, 180, -90], True), ([3.25]*9, False))
        for params in ((60, 3.5, .45, -.8), (30, 1.2, 1, 0), (30, 2, .5, .5),
                       (240, .25, .05, -3), (1, 12, 3, 3), (30, 2, 1-1e-12, .4),
                       (30, 2, 1+1e-12, .4), (55, 3, 1.7, -.4)):
            for values, angles in tracks:
                for loop in (True, False):
                    cases.append([values, *params, loop, angles])
                    reference.append(filter_track(values, *params, loop=loop, angles=angles))
        script = """
            const assert = require("node:assert/strict");
            const fs = require("node:fs");
            const vm = require("node:vm");
            const api = require(process.argv[1]);
            assert.equal(globalThis.PetDynamics, api);
            const sandbox = {};
            vm.runInNewContext(fs.readFileSync(process.argv[1], "utf8"), sandbox);
            const inline = sandbox.PetDynamics.filterTrack;
            const rows = JSON.parse(fs.readFileSync(0, "utf8"));
            for (const args of [ [[], 30, 1, 1, 0], [[NaN], 30, 1, 1, 0],
                    [[0], 241, 1, 1, 0], [[0], 30, .2, 1, 0], [[0], 30, 2, 0, 0],
                    [[0], 30, 2, 1, 4], [[0], 30, 2, 1, Infinity] ]) {
                assert.throws(() => api.filterTrack(...args), RangeError);
            }
            const out = rows.map(args => {
                const y = api.filterTrack(...args);
                assert.deepEqual(Array.from(inline(...args)), y);
                return y;
            });
            process.stdout.write(JSON.stringify(out));
        """
        result = subprocess.run(["node", "-e", script, str(JS)], input=json.dumps(cases),
                                stdout=subprocess.PIPE, text=True, check=True)
        output = json.loads(result.stdout)
        self.assertEqual(len(output), len(cases))
        for args, actual, expected in zip(cases, output, reference):
            with self.subTest(args=args):
                self.assertTrack(actual, expected)


if __name__ == "__main__":
    unittest.main()
