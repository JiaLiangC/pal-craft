// Analytic zero-order hold. Keep the operation order aligned with second_order.py.
;(function (root) {
    "use strict";

    function transition(h, z) {
        let c, s;
        if (z > 1) {
            const k = Math.sqrt((z - 1) * (z + 1));
            const slow = Math.exp(-h / (z + k));
            const fast = Math.exp(-h * (z + k));
            c = (slow + fast) / 2;
            s = -slow * Math.expm1(-2 * k * h) / (2 * k);
        } else {
            const decay = Math.exp(-z * h);
            const k = Math.sqrt((1 - z) * (1 + z));
            c = decay * Math.cos(k * h);
            s = decay * (k ? Math.sin(k * h) / k : h);
        }
        return [c + z * s, s, c - z * s];
    }

    function filterTrack(values, fps, f, z, r, loop = true, angles = false) {
        for (const [name, x, lo, hi] of [["fps", fps, 1, 240], ["f", f, .25, 12],
                                       ["z", z, .05, 3], ["r", r, -3, 3]]) {
            if (!Number.isFinite(x) || x < lo || x > hi) {
                throw new RangeError(name + " must be finite in [" + lo + ", " + hi + "]");
            }
        }
        const samples = Array.from(values);
        if (!samples.length || !samples.every(Number.isFinite)) {
            throw new RangeError("expected a nonempty track of finite numbers");
        }
        const h = 2 * Math.PI * f / fps;
        const [a, b, d] = transition(h, z);
        const impulse = r * z;
        let last = loop ? samples[samples.length - 1] : samples[0];
        const steps = samples.map(value => {
            let delta = value - last;
            if (angles) {
                delta %= 360;
                if (delta > 180) delta -= 360;
                else if (delta < -180) delta += 360;
            }
            last = value;
            return delta;
        });

        // The jump acts on (tracking error, velocity / omega) before the hold.
        let error = 0, speed = 0;
        function advance(delta) {
            const e = error - delta;
            const v = speed + impulse * delta;
            error = a * e + b * v;
            speed = d * v - b * e;
        }
        if (loop) {
            steps.forEach(advance);
            const [u, v, w] = transition(h * steps.length, z);
            const det = (1 - u) * (1 - w) + v * v;
            const initialError = ((1 - w) * error + v * speed) / det;
            speed = ((1 - u) * speed - v * error) / det;
            error = initialError;
        }
        let target = samples[0];
        return steps.map((delta, i) => {
            if (i) target = angles ? target + delta : samples[i];
            advance(delta);
            const value = target + error;
            if (!Number.isFinite(value)) throw new RangeError("nonfinite second-order response");
            return value;
        });
    }

    root.PetDynamics = { filterTrack };
    if (typeof module !== "undefined" && module.exports) module.exports = root.PetDynamics;
})(globalThis);
