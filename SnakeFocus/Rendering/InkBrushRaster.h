#ifndef INK_BRUSH_RASTER_H
#define INK_BRUSH_RASTER_H

#include <stdint.h>

// (x,y) is a destination pixel position; (u,v) is a position in mip-level texels.
typedef struct { double x, y, u, v; } InkVertex;
typedef struct { uint32_t *pixels; int width, height; } InkTarget;

// Each RGB texel occupies three 16-bit lanes. Rows store the texture, its
// horizontal reflection, and one gutter texel. The last row is repeated too.
typedef struct { const uint64_t *texels; int width, height; } InkMip;

void InkRasterQuad(InkTarget target, InkMip mip, InkVertex backA, InkVertex flankA,
                   InkVertex backB, InkVertex flankB);

#endif
