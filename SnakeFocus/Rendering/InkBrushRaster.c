#include "InkBrushRaster.h"
#include <math.h>

enum { coordinateBits = 16, subpixels = 1 << coordinateBits, blendUnit = 256 };

static inline uint64_t mixRGB(uint64_t a, uint64_t b, unsigned weight) {
    // The spare byte in each lane isolates the multiply-and-add from its neighbors.
    return ((a * (blendUnit - weight) + b * weight) >> 8) & UINT64_C(0x00ff00ff00ff);
}

static inline uint32_t sample(InkMip mip, int64_t u, int64_t v) {
    const int period = 2 * mip.width;
    const int stride = period + 1;
    const int column = (int)(u >> coordinateBits) & (period - 1);
    int row = (int)(v >> coordinateBits);
    if (row < 0) row = 0;
    if (row >= mip.height) row = mip.height - 1;
    const unsigned fractionU = (u >> 8) & 255;
    const unsigned fractionV = (v >> 8) & 255;
    const uint64_t *top = mip.texels + row * stride + column;
    const uint64_t *bottom = top + stride;
    const uint64_t rgb = mixRGB(mixRGB(top[0], top[1], fractionU),
                                mixRGB(bottom[0], bottom[1], fractionU), fractionV);
    return (uint32_t)((rgb & 255) | ((rgb >> 8) & 0xff00) | ((rgb >> 16) & 0xff0000) | 0xff000000);
}

static inline void sortByY(InkVertex *a, InkVertex *b) {
    if (a->y > b->y) {
        const InkVertex first = *a;
        *a = *b;
        *b = first;
    }
}

static void triangle(InkTarget target, InkMip mip, InkVertex a, InkVertex b, InkVertex c) {
    sortByY(&a, &b);
    sortByY(&b, &c);
    sortByY(&a, &b);
    const int firstY = (int)fmax(0, ceil(a.y - 0.5));
    const int endY = (int)fmin(target.height, ceil(c.y - 0.5));
    const double area = (b.x-a.x) * (c.y-a.y) - (c.x-a.x) * (b.y-a.y);
    if (firstY >= endY || fabs(area) < 0.000001) return;

    const double du = ((b.u-a.u) * (c.y-a.y) - (c.u-a.u) * (b.y-a.y)) / area;
    const double dv = ((b.v-a.v) * (c.y-a.y) - (c.v-a.v) * (b.y-a.y)) / area;
    const int64_t stepU = llround(du * subpixels);
    const int64_t stepV = llround(dv * subpixels);
    for (int y = firstY; y < endY; y++) {
        const double scan = y + 0.5;
        const double t = (scan-a.y) / (c.y-a.y);
        const double longEdge = a.x + t * (c.x-a.x);
        const InkVertex *low = scan < b.y ? &a : &b;
        const InkVertex *high = scan < b.y ? &b : &c;
        const double shortEdge = low->x + (scan-low->y) / (high->y-low->y) * (high->x-low->x);

        // Half-open spans on both edges give the diagonal between triangles one owner.
        const int firstX = (int)fmax(0, ceil(fmin(longEdge, shortEdge) - 0.5));
        const int endX = (int)fmin(target.width, ceil(fmax(longEdge, shortEdge) - 0.5));
        if (firstX >= endX) continue;
        const double offset = firstX + 0.5 - longEdge;
        int64_t u = llround((a.u + t * (c.u-a.u) + offset * du) * subpixels);
        int64_t v = llround((a.v + t * (c.v-a.v) + offset * dv) * subpixels);
        uint32_t *pixel = target.pixels + y * target.width + firstX;
        for (int x = firstX; x < endX; x++, pixel++, u += stepU, v += stepV) {
            *pixel = sample(mip, u, v);
        }
    }
}

void InkRasterQuad(InkTarget target, InkMip mip, InkVertex backA, InkVertex flankA,
                   InkVertex backB, InkVertex flankB) {
    triangle(target, mip, backA, flankA, flankB);
    triangle(target, mip, backA, flankB, backB);
}
