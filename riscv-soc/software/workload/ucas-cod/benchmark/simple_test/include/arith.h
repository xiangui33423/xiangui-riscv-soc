#pragma once

#include <stdint.h>

typedef struct {
    uint32_t q, r;
} mdiv_t;

#define bit(d, i) ((d >> i) & 1)

#define bit_set(d, i, b) (d | (b << i))

static mdiv_t mdiv_u(uint32_t N, uint32_t D)
{
    if (D == 0U) {
        mdiv_t t = { 0U, N };
        return t;
    }
    mdiv_t t = { N / D, N % D };
    return t;
}

static mdiv_t mdiv(int32_t N, int32_t D)
{
    if (D == 0) {
        mdiv_t z = { 0, (uint32_t)N };
        return z;
    }

    // Keep historical semantics used by benchmarks:
    // q uses floor-style division on |D|, and r is always in [0, |D|).
    int32_t d = (D < 0) ? -D : D;
    int32_t q = N / d;
    int32_t r = N % d;

    if (r < 0) {
        q -= 1;
        r += d;
    }

    if (D < 0) {
        q = -q;
    }

    mdiv_t t = { (uint32_t)q, (uint32_t)r };
    return t;
}

static uint32_t mmul_u(uint32_t X, uint32_t Y)
{
    return X * Y;
}

static int32_t mmul(int32_t X, int32_t Y)
{
    return X * Y;
}
