/* The C library a WASI program's number runtime calls (wasm-toolchain follow-up wasi-numbers):
 * snprintf for "%.*f", "%.*e" and "%lld", strtod, strtof and atoll, with no library beneath them.
 * Exact: a double's decimal expansion is produced digit by digit from its bits (a big number of
 * 32-bit limbs) and rounded half to even, as a C library's printf does; a decimal string is read
 * into a big number and divided by long division to 55 to 57 quotient bits, then rounded half to
 * even, as a C library's strtod does. */
typedef unsigned char u8;
typedef unsigned int u32;
typedef unsigned long long u64;
typedef long long i64;
typedef __builtin_va_list va_list;
#define va_start(a, b) __builtin_va_start(a, b)
#define va_end(a) __builtin_va_end(a)

/* The variable arguments are read from the va_list's buffer by hand, not with `va_arg`: for a 32-bit
 * pointer `va_arg` aligns a double by `llvm.ptrmask.p0.i32`, which LLVM checks against the module's
 * data layout, and a runtime unit carries none (the target's is applied after the text is read). On
 * wasm32 the buffer holds each argument at its own alignment (an `int` in 4 bytes, an `i64` or a
 * `double` in 8, 8-aligned); on a 64-bit Apple target, where this source is also checked against the host's
 * C library, every argument has an 8-byte slot. */
#ifdef __wasm32__
#define WN_INT_SLOT 4
#else
#define WN_INT_SLOT 8
#endif
typedef unsigned long wn_uptr;
static char *wn_next(va_list *ap, unsigned size, unsigned align) {
    char **cur = (char **)ap;
    wn_uptr a = ((wn_uptr)*cur + (align - 1)) & ~(wn_uptr)(align - 1);
    *cur = (char *)(a + size);
    return (char *)a;
}
static int wn_arg_int(va_list *ap) { return *(int *)wn_next(ap, WN_INT_SLOT, WN_INT_SLOT); }
static i64 wn_arg_i64(va_list *ap) { return *(i64 *)wn_next(ap, 8, 8); }
static double wn_arg_double(va_list *ap) { return *(double *)wn_next(ap, 8, 8); }

#define CAP 130

static int wn_bitlen64(u64 v) {
    int n = 0;
    while (v) { n++; v >>= 1; }
    return n;
}

/* ---- a big number: little-endian 32-bit limbs, n of them in use (no leading zero limb) ---- */

static void wn_trim(u32 *w, int *n) {
    while (*n > 0 && w[*n - 1] == 0) (*n)--;
}

static void wn_mul_add(u32 *w, int *n, u32 m, u32 add) {
    u64 c = add;
    for (int i = 0; i < *n; i++) {
        u64 t = (u64)w[i] * m + c;
        w[i] = (u32)t;
        c = t >> 32;
    }
    if (c && *n < CAP) w[(*n)++] = (u32)c;
}

static u32 wn_div_small(u32 *w, int *n, u32 d) {
    u64 r = 0;
    for (int i = *n - 1; i >= 0; i--) {
        u64 cur = (r << 32) | w[i];
        w[i] = (u32)(cur / d);
        r = cur % d;
    }
    wn_trim(w, n);
    return (u32)r;
}

static int wn_bits_of(const u32 *w, int n) {
    if (n == 0) return 0;
    return (n - 1) * 32 + wn_bitlen64(w[n - 1]);
}

static void wn_shl(u32 *w, int *n, int k) {
    if (*n == 0 || k == 0) return;
    int limbs = k / 32, bits = k % 32;
    int top = *n + limbs + 1;
    if (top > CAP) top = CAP;
    for (int i = top - 1; i >= 0; i--) {
        int src = i - limbs;
        u64 lo = (src >= 0 && src < *n) ? w[src] : 0;
        u64 hi = (src - 1 >= 0 && src - 1 < *n) ? w[src - 1] : 0;
        w[i] = bits ? (u32)((lo << bits) | (hi >> (32 - bits))) : (u32)lo;
    }
    *n = top;
    wn_trim(w, n);
}

static void wn_shr1(u32 *w, int *n) {
    for (int i = 0; i < *n; i++) {
        u32 next = (i + 1 < *n) ? w[i + 1] : 0;
        w[i] = (w[i] >> 1) | (next << 31);
    }
    wn_trim(w, n);
}

static int wn_cmp(const u32 *a, int an, const u32 *b, int bn) {
    if (an != bn) return an > bn ? 1 : -1;
    for (int i = an - 1; i >= 0; i--) {
        if (a[i] != b[i]) return a[i] > b[i] ? 1 : -1;
    }
    return 0;
}

static void wn_sub(u32 *a, int *an, const u32 *b, int bn) {
    u64 borrow = 0;
    for (int i = 0; i < *an; i++) {
        u64 bv = (i < bn ? b[i] : 0) + borrow;
        u64 av = a[i];
        if (av >= bv) { a[i] = (u32)(av - bv); borrow = 0; }
        else { a[i] = (u32)(av + 4294967296ULL - bv); borrow = 1; }
    }
    wn_trim(a, an);
}

static void wn_set64(u32 *w, int *n, u64 v) {
    w[0] = (u32)v;
    w[1] = (u32)(v >> 32);
    *n = 2;
    wn_trim(w, n);
}

/* w * 10^k */
static void wn_mul_pow10(u32 *w, int *n, int k) {
    while (k >= 9) { wn_mul_add(w, n, 1000000000u, 0); k -= 9; }
    u32 m = 1;
    while (k-- > 0) m *= 10;
    if (m > 1) wn_mul_add(w, n, m, 0);
}

/* ---- printing ---- */

typedef struct { char *buf; u64 cap; u64 len; } out_t;

static void wn_put(out_t *o, char c) {
    if (o->cap > 0 && o->len + 1 < o->cap) o->buf[o->len] = c;
    o->len++;
}

#define MAXDIG 1250

/* |x|'s exact decimal digits: dg[0] is a zero for a carry to land in, then the integer part's
 * digits (*ni of them, none for 0), then the fraction's, all of them. Returns the count, dg[0] counted. */
static int wn_exact_digits(u64 bits, u8 *dg, int *ni) {
    u64 fr = bits & 0xFFFFFFFFFFFFFULL;
    int ex = (int)((bits >> 52) & 0x7FF);
    u64 m = ex == 0 ? fr : (fr | (1ULL << 52));
    int e = ex == 0 ? -1074 : ex - 1075;
    int tot = 1;
    dg[0] = 0;
    *ni = 0;
    if (m == 0) return tot;
    u32 ip[40];
    int ipn = 0;
    if (e >= 0) {
        wn_set64(ip, &ipn, m);
        wn_shl(ip, &ipn, e);
    } else {
        int shift = -e;
        if (shift < 64) wn_set64(ip, &ipn, m >> shift);
    }
    if (ipn > 0) {
        u32 chunk[40];
        int nc = 0;
        while (ipn > 0) chunk[nc++] = wn_div_small(ip, &ipn, 1000000000u);
        for (int c = nc - 1; c >= 0; c--) {
            char t[9];
            u32 v = chunk[c];
            for (int k = 8; k >= 0; k--) { t[k] = (char)(v % 10); v /= 10; }
            int from = 0;
            if (c == nc - 1) while (from < 8 && t[from] == 0) from++;
            for (int k = from; k < 9; k++) dg[tot++] = (u8)t[k];
        }
        *ni = tot - 1;
    }
    if (e < 0) {
        int shift = -e;
        u64 frac = shift < 64 ? (m & ((1ULL << shift) - 1)) : m;
        int limbs = (shift + 31) / 32;
        int pad = limbs * 32 - shift;
        u32 f[40];
        for (int i = 0; i < limbs; i++) f[i] = 0;
        /* frac << pad, over at most three limbs */
        u32 t[4];
        int tn = 0;
        wn_set64(t, &tn, frac);
        t[2] = 0; t[3] = 0;
        if (tn < 3) tn = 3;
        {
            u64 c = 0;
            for (int i = 0; i < 3; i++) {
                u64 v = ((u64)t[i] << pad) | c;
                t[i] = (u32)v;
                c = v >> 32;
            }
        }
        for (int i = 0; i < 3 && i < limbs; i++) f[i] = t[i];
        int lo = 0;
        while (lo < limbs && f[lo] == 0) lo++;
        while (lo < limbs) {
            u64 carry = 0;
            for (int i = lo; i < limbs; i++) {
                u64 v = (u64)f[i] * 10 + carry;
                f[i] = (u32)v;
                carry = v >> 32;
            }
            dg[tot++] = (u8)carry;
            while (lo < limbs && f[lo] == 0) lo++;
        }
    }
    return tot;
}

/* Drop the digits from index `cut` on, rounding half to even on what is dropped. */
static int wn_round_at(u8 *dg, int tot, int cut) {
    if (cut >= tot) return tot;
    int up = dg[cut] > 5;
    if (dg[cut] == 5) {
        int any = 0;
        for (int i = cut + 1; i < tot; i++) if (dg[i]) { any = 1; break; }
        up = any || (dg[cut - 1] & 1);
    }
    if (up) {
        int i = cut - 1;
        while (dg[i] == 9) { dg[i] = 0; i--; }
        dg[i]++;
    }
    return cut;
}

static int wn_digit(const u8 *dg, int tot, int k) {
    return k < tot ? dg[k] : 0;
}

static void wn_emit_f(out_t *o, u64 bits, int d) {
    u8 dg[MAXDIG];
    int ni;
    int tot = wn_exact_digits(bits, dg, &ni);
    int pt = 1 + ni;
    tot = wn_round_at(dg, tot, pt + d);
    if (bits >> 63) wn_put(o, '-');
    int from = dg[0] ? 0 : 1;
    if (from >= pt) wn_put(o, '0');
    for (int i = from; i < pt; i++) wn_put(o, (char)('0' + dg[i]));
    if (d > 0) {
        wn_put(o, '.');
        for (int k = 0; k < d; k++) wn_put(o, (char)('0' + wn_digit(dg, tot, pt + k)));
    }
}

static void wn_emit_e(out_t *o, u64 bits, int p) {
    u8 dg[MAXDIG];
    int ni;
    int tot = wn_exact_digits(bits, dg, &ni);
    int f = 1;
    while (f < tot && dg[f] == 0) f++;
    int zero = f >= tot;
    int exp10 = 0;
    if (!zero) {
        exp10 = ni - f;
        tot = wn_round_at(dg, tot, f + p + 1);
        if (dg[f - 1]) { f--; exp10++; }
    } else {
        f = 1;
    }
    if (bits >> 63) wn_put(o, '-');
    wn_put(o, (char)('0' + (zero ? 0 : dg[f])));
    if (p > 0) {
        wn_put(o, '.');
        for (int k = 1; k <= p; k++) wn_put(o, (char)('0' + (zero ? 0 : wn_digit(dg, tot, f + k))));
    }
    wn_put(o, 'e');
    wn_put(o, exp10 < 0 ? '-' : '+');
    int a = exp10 < 0 ? -exp10 : exp10;
    if (a >= 100) wn_put(o, (char)('0' + a / 100));
    wn_put(o, (char)('0' + (a / 10) % 10));
    wn_put(o, (char)('0' + a % 10));
}

static void wn_emit_d(out_t *o, i64 v) {
    char t[24];
    int n = 0;
    u64 a = v < 0 ? 0 - (u64)v : (u64)v;
    if (a == 0) t[n++] = '0';
    while (a) { t[n++] = (char)('0' + a % 10); a /= 10; }
    if (v < 0) wn_put(o, '-');
    while (n > 0) wn_put(o, t[--n]);
}

int snprintf(char *buf, u64 cap, const char *fmt, ...) {
    out_t o;
    o.buf = buf; o.cap = cap; o.len = 0;
    va_list ap;
    va_start(ap, fmt);
    for (const char *s = fmt; *s; s++) {
        if (*s != '%') { wn_put(&o, *s); continue; }
        s++;
        int prec = -1;
        if (*s == '.') {
            s++;
            if (*s == '*') { prec = wn_arg_int(&ap); s++; }
            else { prec = 0; while (*s >= '0' && *s <= '9') { prec = prec * 10 + (*s - '0'); s++; } }
        }
        int ll = 0;
        while (*s == 'l') { ll++; s++; }
        if (*s == 'f' || *s == 'e') {
            double x = wn_arg_double(&ap);
            u64 bits;
            __builtin_memcpy(&bits, &x, 8);
            if (prec < 0) prec = 6;
            if (*s == 'f') wn_emit_f(&o, bits, prec); else wn_emit_e(&o, bits, prec);
        } else if (*s == 'd') {
            i64 v = ll ? wn_arg_i64(&ap) : (i64)wn_arg_int(&ap);
            wn_emit_d(&o, v);
        } else if (*s == '%') {
            wn_put(&o, '%');
        } else {
            break;
        }
    }
    va_end(ap);
    if (o.cap > 0) buf[o.len + 1 < o.cap ? o.len : o.cap - 1] = 0;
    return (int)o.len;
}

/* ---- reading ---- */

/* Q * 2^-s (and a sticky bit for what lies below Q) rounded to P bits, as the bits of a float with
 * the given exponent range, without its sign. */
static u64 wn_finish(u64 q, int s, int sticky, int p, int emin, int emax, int bias) {
    int bq = wn_bitlen64(q);
    int ex = bq - 1 - s;
    int kb = ex >= emin ? p : p - (emin - ex);
    u64 inf = (u64)(emax + 1 + bias) << (p - 1);
    if (kb < 0) return 0;
    int dropped = bq - kb;
    u64 mant;
    if (dropped <= 0) {
        mant = q << (-dropped);
    } else {
        mant = q >> dropped;
        u64 rem = q & ((1ULL << dropped) - 1);
        u64 half = 1ULL << (dropped - 1);
        if (rem > half || (rem == half && (sticky || (mant & 1)))) mant++;
    }
    if (ex >= emin) {
        if (mant == (1ULL << p)) { mant >>= 1; ex++; }
        if (ex > emax) return inf;
        return ((u64)(ex + bias) << (p - 1)) | (mant & ((1ULL << (p - 1)) - 1));
    }
    return mant;
}

static int wn_lower(int c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }

static int wn_word(const char *s, const char *w) {
    int i = 0;
    while (w[i]) { if (wn_lower(s[i]) != w[i]) return 0; i++; }
    return i;
}

/* The float a decimal string holds, as bits, and where it ends. */
static u64 wn_read_float(const char *s, const char **endp, int p, int emin, int emax, int bias) {
    const char *start = s;
    while (*s == ' ' || (*s >= 9 && *s <= 13)) s++;
    u64 sign = 0;
    if (*s == '-') { sign = 1; s++; } else if (*s == '+') s++;
    u64 signbit = sign << (p == 53 ? 63 : 31);
    u64 inf = (u64)(emax + 1 + bias) << (p - 1);
    int w = wn_word(s, "infinity");
    if (!w) w = wn_word(s, "inf");
    if (w) { if (endp) *endp = s + w; return signbit | inf; }
    w = wn_word(s, "nan");
    if (w) { if (endp) *endp = s + w; return signbit | inf | (1ULL << (p - 2)); }
    u32 d[100];
    int dn = 0;
    int nsig = 0, e10 = 0, sticky = 0, seen = 0, dot = 0;
    for (;; s++) {
        char c = *s;
        if (c == '.' && !dot) { dot = 1; continue; }
        if (c < '0' || c > '9') break;
        seen = 1;
        if (nsig == 0 && c == '0') { if (dot) e10--; continue; }
        if (nsig < 800) { wn_mul_add(d, &dn, 10, (u32)(c - '0')); nsig++; if (dot) e10--; }
        else { if (c != '0') sticky = 1; if (!dot) e10++; }
    }
    if (!seen) { if (endp) *endp = start; return 0; }
    if (*s == 'e' || *s == 'E') {
        const char *t = s + 1;
        int neg = 0;
        if (*t == '-') { neg = 1; t++; } else if (*t == '+') t++;
        if (*t >= '0' && *t <= '9') {
            int ev = 0;
            while (*t >= '0' && *t <= '9') { if (ev < 100000) ev = ev * 10 + (*t - '0'); t++; }
            e10 += neg ? -ev : ev;
            s = t;
        }
    }
    if (endp) *endp = s;
    if (nsig == 0) return signbit;
    if (sticky) { wn_mul_add(d, &dn, 10, 1); nsig++; e10--; }
    if (nsig + e10 > 310) return signbit | inf;
    if (nsig + e10 < -330) return signbit;
    u64 q;
    int sh = 0, st = 0;
    if (e10 >= 0) {
        wn_mul_pow10(d, &dn, e10);
        int bl = wn_bits_of(d, dn);
        if (bl <= 62) {
            q = (u64)d[0] | (dn > 1 ? (u64)d[1] << 32 : 0);
        } else {
            int drop = bl - 62;
            u32 t[CAP];
            for (int i = 0; i < dn; i++) t[i] = d[i];
            /* the dropped bits: any set below `drop` */
            for (int i = 0; i < drop / 32; i++) if (t[i]) st = 1;
            if (drop % 32 && (t[drop / 32] & ((1u << (drop % 32)) - 1))) st = 1;
            q = 0;
            for (int b = 0; b < 62; b++) {
                int idx = drop + b;
                if (t[idx / 32] >> (idx % 32) & 1) q |= 1ULL << b;
            }
            sh = -drop;
        }
    } else {
        u32 b[CAP], r[CAP], t[CAP];
        int bn = 0, rn, tn;
        b[0] = 1; bn = 1;
        wn_mul_pow10(b, &bn, -e10);
        int bld = wn_bits_of(d, dn), blb = wn_bits_of(b, bn);
        int sc = p + 2 + blb - bld;
        for (int i = 0; i < dn; i++) r[i] = d[i];
        rn = dn;
        if (sc >= 0) wn_shl(r, &rn, sc); else wn_shl(b, &bn, -sc);
        for (int i = 0; i < bn; i++) t[i] = b[i];
        tn = bn;
        wn_shl(t, &tn, p + 3);
        q = 0;
        for (int i = p + 3; i >= 0; i--) {
            if (wn_cmp(r, rn, t, tn) >= 0) { wn_sub(r, &rn, t, tn); q |= 1ULL << i; }
            wn_shr1(t, &tn);
        }
        st = rn != 0;
        sh = sc;
    }
    return signbit | wn_finish(q, sh, st, p, emin, emax, bias);
}

double strtod(const char *s, char **endp) {
    u64 bits = wn_read_float(s, (const char **)endp, 53, -1022, 1023, 1023);
    double x;
    __builtin_memcpy(&x, &bits, 8);
    return x;
}

float strtof(const char *s, char **endp) {
    u64 bits = wn_read_float(s, (const char **)endp, 24, -126, 127, 127);
    u32 b = (u32)bits;
    float x;
    __builtin_memcpy(&x, &b, 4);
    return x;
}

i64 atoll(const char *s) {
    while (*s == ' ' || (*s >= 9 && *s <= 13)) s++;
    int neg = 0;
    if (*s == '-') { neg = 1; s++; } else if (*s == '+') s++;
    u64 v = 0;
    while (*s >= '0' && *s <= '9') { v = v * 10 + (u64)(*s - '0'); s++; }
    return (i64)(neg ? 0 - v : v);
}
