#pragma once

#define mul_tmpl(suffix, ty) static inline ty mul_##suffix(ty x, ty y) \
{ \
    return x * y; \
}

mul_tmpl(i, int)
mul_tmpl(ll, long long)

unsigned long mul(unsigned long a, unsigned long b);
