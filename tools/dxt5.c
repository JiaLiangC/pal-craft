/* BC3 for premultiplied RGBA rows. Keep integer rounding in sync with dxt5.py. */
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef const uint8_t *Pixel;

static void little(uint8_t *out, uint64_t bits, int bytes) {
    for (int i = 0; i < bytes; ++i)
        out[i] = (uint8_t)(bits >> (8 * i));
}

static uint16_t alpha_block(Pixel p[16], uint8_t *out) {
    int lo = 255, hi = 0, first = 255, last = 0;
    for (int i = 0; i < 16; ++i) {
        int a = p[i][3];
        if (a < lo) lo = a;
        if (a > hi) hi = a;
        if (a && a < first) first = a;
        if (a < 255 && a > last) last = a;
    }
    int hard_edges = lo == 0 && hi == 255 && first <= last;
    int steps = hard_edges ? 5 : 7;
    int table[8] = {hard_edges ? first : hi, hard_edges ? last : lo, 0, 0, 0, 0, 0, 255};
    for (int k = 1; k < steps; ++k)
        table[k + 1] = ((steps - k) * table[0] + k * table[1]) / steps;
    out[0] = table[0];
    out[1] = table[1];
    uint64_t bits = 0;
    uint16_t transparent = 0;
    for (int i = 0; i < 16; ++i) {
        int best = 0;
        for (int k = 1; k < 8; ++k)
            if (abs(p[i][3] - table[k]) < abs(p[i][3] - table[best])) best = k;
        bits |= (uint64_t)best << (3 * i);
        if (!table[best]) transparent |= 1u << i;
    }
    little(out + 2, bits, 6);
    return transparent;
}

static int rgb565(const int rgb[3]) {
    return ((rgb[0] * 31 + 127) / 255 << 11) |
           ((rgb[1] * 63 + 127) / 255 << 5) | ((rgb[2] * 31 + 127) / 255);
}

static void expand(int c, int rgb[3]) {
    int r = c >> 11, g = (c >> 5) & 63, b = c & 31;
    rgb[0] = (r << 3) | (r >> 2);
    rgb[1] = (g << 2) | (g >> 4);
    rgb[2] = (b << 3) | (b >> 2);
}

static int rounded(int value, int divisor) {
    if (value <= 0) return 0;
    if (value >= 255 * divisor) return 255;
    return (value + divisor / 2) / divisor;
}

static void color_block(Pixel p[16], uint16_t transparent, uint8_t *out) {
    int lo[3] = {255, 255, 255}, hi[3] = {0}, sum[3] = {0}, count = 0;
    for (int i = 0; i < 16; ++i) {
        if (transparent & (1u << i)) continue;
        ++count;
        for (int j = 0; j < 3; ++j) {
            int v = p[i][j];
            if (v < lo[j]) lo[j] = v;
            if (v > hi[j]) hi[j] = v;
            sum[j] += v;
        }
    }
    /* Orient the bounding box diagonal by covariance with the widest channel. */
    int axis = 0;
    for (int j = 1; j < 3; ++j)
        if (hi[j] - lo[j] > hi[axis] - lo[axis]) axis = j;
    for (int j = 0; !transparent && j < 3; ++j) {
        int cov = 0;
        for (int i = 0; i < 16; ++i)
            if (p[i][3]) cov += (count * p[i][axis] - sum[axis]) * p[i][j];
        if (cov < 0) {
            int tmp = hi[j];
            hi[j] = lo[j];
            lo[j] = tmp;
        }
    }

    int best = INT_MAX;
    for (int pass = 0; pass < 3; ++pass) {
        int c0 = rgb565(hi), c1 = transparent ? 0 : rgb565(lo);
        if (c0 < c1) {
            int tmp = c0;
            c0 = c1;
            c1 = tmp;
        }
        if (c0 == c1) {
            if (c0 == 0) ++c0;
            else --c1;
        }
        int table[4][3];
        expand(c0, table[0]);
        expand(c1, table[1]);
        for (int j = 0; j < 3; ++j) {
            table[2][j] = (2 * table[0][j] + table[1][j]) / 3;
            table[3][j] = (table[0][j] + 2 * table[1][j]) / 3;
        }
        uint32_t bits = 0;
        int error = 0, aa = 0, ab = 0, bb = 0, ax[3] = {0}, bx[3] = {0};
        for (int i = 0; i < 16; ++i) {
            /* Premultiplied blending adds RGB even when decoded alpha is zero. */
            if (transparent & (1u << i)) {
                bits |= 1u << (2 * i);
                continue;
            }
            int index = 0, distance = INT_MAX;
            for (int k = 0; k < 4; ++k) {
                int r = p[i][0] - table[k][0], g = p[i][1] - table[k][1];
                int b = p[i][2] - table[k][2], d = r*r + g*g + b*b;
                if (d < distance) {
                    distance = d;
                    index = k;
                }
            }
            bits |= (uint32_t)index << (2 * i);
            error += distance;
            /* Normal equations for 3*pixel ~= a*endpoint0 + b*endpoint1. */
            static const int weight[4] = {3, 0, 2, 1};
            int a = weight[index], b = 3 - a;
            aa += a*a;
            ab += a*b;
            bb += b*b;
            for (int j = 0; j < 3; ++j) {
                ax[j] += 3 * a * p[i][j];
                bx[j] += 3 * b * p[i][j];
            }
        }
        if (error >= best) break;
        best = error;
        little(out, c0, 2);
        little(out + 2, c1, 2);
        little(out + 4, bits, 4);
        if (!error || pass == 2) break;
        if (transparent) {
            /* With endpoint 1 pinned to black only endpoint 0 is unknown. */
            if (!aa) break;
            for (int j = 0; j < 3; ++j) hi[j] = rounded(ax[j], aa);
            continue;
        }
        int det = aa * bb - ab * ab;
        if (!det) break;
        for (int j = 0; j < 3; ++j) {
            hi[j] = rounded(bb * ax[j] - ab * bx[j], det);
            lo[j] = rounded(aa * bx[j] - ab * ax[j], det);
        }
    }
}

void encode_bc3(const uint8_t *src, int width, int height, uint8_t *out) {
    for (int y = 0; y < height; y += 4) {
        for (int x = 0; x < width; x += 4, out += 16) {
            Pixel p[16];
            int visible = 0;
            for (int i = 0; i < 16; ++i) {
                int u = x + i % 4, v = y + i / 4;
                if (u >= width) u = width - 1;
                if (v >= height) v = height - 1;
                p[i] = src + 4 * (v * width + u);
                visible |= p[i][3];
            }
            if (!visible) {
                memset(out, 0, 16);
                continue;
            }
            uint16_t transparent = alpha_block(p, out);
            color_block(p, transparent, out + 8);
        }
    }
}
