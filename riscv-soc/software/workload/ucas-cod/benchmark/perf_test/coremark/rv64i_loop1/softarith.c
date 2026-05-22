typedef unsigned long long u64;
typedef long long s64;

static u64 udivmod64(u64 num, u64 den, u64 *rem) {
    u64 q = 0, r = 0;
    if (den == 0) {
        if (rem) *rem = 0;
        return ~0ull;
    }
    for (int i = 63; i >= 0; --i) {
        r = (r << 1) | ((num >> i) & 1ull);
        if (r >= den) {
            r -= den;
            q |= (1ull << i);
        }
    }
    if (rem) *rem = r;
    return q;
}

u64 __muldi3(u64 a, u64 b) {
    u64 res = 0;
    while (b) {
        if (b & 1ull) res += a;
        a <<= 1;
        b >>= 1;
    }
    return res;
}

u64 __udivdi3(u64 a, u64 b) {
    return udivmod64(a, b, (u64 *)0);
}

u64 __umoddi3(u64 a, u64 b) {
    u64 r;
    (void)udivmod64(a, b, &r);
    return r;
}

s64 __divdi3(s64 a, s64 b) {
    int neg = ((a < 0) ^ (b < 0));
    u64 ua = (a < 0) ? (0ull - (u64)a) : (u64)a;
    u64 ub = (b < 0) ? (0ull - (u64)b) : (u64)b;
    u64 q = __udivdi3(ua, ub);
    return neg ? (s64)(0ull - q) : (s64)q;
}

s64 __moddi3(s64 a, s64 b) {
    int neg = (a < 0);
    u64 ua = (a < 0) ? (0ull - (u64)a) : (u64)a;
    u64 ub = (b < 0) ? (0ull - (u64)b) : (u64)b;
    u64 r = __umoddi3(ua, ub);
    return neg ? (s64)(0ull - r) : (s64)r;
}
