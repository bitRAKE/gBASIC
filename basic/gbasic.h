/* gbasic.h -- runtime of the C projection.
   Included twice by the generated file: before the program's data, and again after
   it (the DATA readers need the table). Compile with any C99 compiler, link -lm. */
#ifndef GBASIC_H
#define GBASIC_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include <time.h>
#ifdef _WIN32
#include <io.h>
#include <fcntl.h>
#endif

typedef struct S { int n, len; char d[1]; } *str;	/* n < 0: static, 0 pointer: empty */
struct data { int tag; uint64_t bits; str s; };
#define LIT(x) ((str)&(x))

static inline double D(uint64_t b) { double d; memcpy(&d, &b, 8); return d; }

static void fail(const char *m) { printf("Runtime error: %s\n", m); fflush(stdout); exit(1); }
static void gb_start(void) {
#ifdef _WIN32
	_setmode(_fileno(stdin), _O_BINARY);
#endif
}

/* strings are immutable and counted */
static str s_dup(str s) { if (s && s->n > 0) s->n++; return s; }
static void s_drop(str s) { if (s && s->n > 0 && --s->n == 0) free(s); }
static void s_set(str *p, str s) { str o = *p; *p = s; s_drop(o); }
static int s_n(str s) { return s ? s->len : 0; }
static str s_new(const char *d, int len) {
	str s;
	if (len <= 0) return 0;
	s = malloc(sizeof(struct S) + len);
	if (!s) fail("Out of memory");
	s->n = 1; s->len = len; memcpy(s->d, d, len); s->d[len] = 0;
	return s;
}
static str s_add(str a, str b) {
	str r; int n = s_n(a), m = s_n(b);
	if (!m) { s_drop(b); return a; }
	if (!n) { s_drop(a); return b; }
	r = malloc(sizeof(struct S) + n + m);
	if (!r) fail("Out of memory");
	r->n = 1; r->len = n + m; memcpy(r->d, a->d, n); memcpy(r->d + n, b->d, m); r->d[n + m] = 0;
	s_drop(a); s_drop(b);
	return r;
}
static int s_cmp(str a, str b) {
	int n = s_n(a), m = s_n(b), c = 0, k = n < m ? n : m;
	if (k) c = memcmp(a->d, b->d, k);
	if (!c) c = n - m;
	s_drop(a); s_drop(b);
	return c;
}
#define CMP(op, c) \
	static int32_t s_##op(str a, str b) { return -(s_cmp(a, b) c 0); } \
	static int32_t i_##op(int32_t a, int32_t b) { return -(a c b); } \
	static int32_t f_##op(float a, float b) { return -(a c b); } \
	static int32_t d_##op(double a, double b) { return -(a c b); }
CMP(eq, ==) CMP(ne, !=) CMP(lt, <) CMP(le, <=) CMP(gt, >) CMP(ge, >=)

static int32_t s_len(str s) { int n = s_n(s); s_drop(s); return n; }
static int32_t s_asc(str s) { int c; if (!s_n(s)) fail("Illegal function call"); c = (unsigned char)s->d[0]; s_drop(s); return c; }
static str s_part(str s, int at, int n) { str r = n > 0 ? s_new(s->d + at, n) : 0; s_drop(s); return r; }
static str s_left(str s, int32_t n) { if (n < 0) fail("Illegal function call"); return s_part(s, 0, n < s_n(s) ? n : s_n(s)); }
static str s_right(str s, int32_t n) { int k = s_n(s); if (n < 0) fail("Illegal function call"); if (n > k) n = k; return s_part(s, k - n, n); }
static str s_mid(str s, int32_t at, int32_t n) {
	int k = s_n(s);
	if (n < 0 || at < 1) fail("Illegal function call");
	if (--at >= k) n = 0; else if (n > k - at) n = k - at;
	return s_part(s, at, n);
}
static int32_t s_instr(str a, str b) {
	int n = s_n(a), m = s_n(b), i, r = 0;
	for (i = 0; i + m <= n && !r; i++) if (!m || !memcmp(a->d + i, b->d, m)) r = i + 1;
	s_drop(a); s_drop(b);
	return r;
}
static str s_case(str s, char lo, char hi) {
	str r = s_new(s ? s->d : 0, s_n(s)); int i;
	for (i = 0; i < s_n(r); i++) if (r->d[i] >= lo && r->d[i] <= hi) r->d[i] ^= 32;
	s_drop(s);
	return r;
}
static str s_ucase(str s) { return s_case(s, 'a', 'z'); }
static str s_lcase(str s) { return s_case(s, 'A', 'Z'); }
static str i_chr(int32_t n) { char c = (char)n; if (n < 0 || n > 65535) fail("Illegal function call"); return s_new(&c, 1); }

/* numbers as VarBstrFromR8 and VarBstrFromR4 write them: 15 or 7 digits, fixed notation
   while it needs at most that many digits before or after the point */
static void put(double v, char *o, const char *b, int digits) {	/* b = digits of |v| as %e writes them */
	char g[20]; int n = 0, x, i;
	if (v < 0) *o++ = '-';
	x = atoi(strchr(b, 'e') + 1);
	g[n++] = b[0];
	for (i = 2; i <= digits; i++) g[n++] = b[i];
	while (n > 1 && g[n - 1] == '0') n--;
	g[n] = 0;
	if (x >= digits || n - 1 - x > digits && x < 0) {
		*o++ = g[0];
		if (n > 1) o += sprintf(o, ".%s", g + 1);
		sprintf(o, "E%c%02d", x < 0 ? '-' : '+', abs(x));
	} else if (x < 0) {
		o += sprintf(o, "0.");
		for (i = -1; i > x; i--) *o++ = '0';
		strcpy(o, g);
	} else {
		for (i = 0; i <= x; i++) *o++ = i < n ? g[i] : '0';
		if (n > x + 1) { *o++ = '.'; strcpy(o, g + x + 1); } else *o = 0;
	}
}
static void dfmt(double v, char *o) {
	char b[40];
	if (!isfinite(v)) fail("Overflow");
	if (v == 0) { strcpy(o, "0"); return; }
	sprintf(b, "%.14e", fabs(v));
	put(v, o, b, 15);
}
static void ffmt(float v, char *o) {	/* a tie is rounded up, and singles do meet them */
	char b[60], c[80]; int i;
	if (!isfinite(v)) fail("Overflow");
	if (v == 0) { strcpy(o, "0"); return; }
	sprintf(b, "%.40e", fabs((double)v));
	if (b[8] >= '5') {
		for (i = 7; i >= 0 && (i == 1 || b[i] == '9'); i--) if (i != 1) b[i] = '0';
		if (i >= 0) b[i]++;
		else {			/* 9.999999 -> 10 */
			sprintf(c, "1.0000000e%d", atoi(strchr(b, 'e') + 1) + 1);
			put(v, o, c, 7);
			return;
		}
	}
	put(v, o, b, 7);
}
static str f_str(float v) { char b[64]; ffmt(v, b); return s_new(b, (int)strlen(b)); }
static str d_str(double v) { char b[64]; dfmt(v, b); return s_new(b, (int)strlen(b)); }
static str i_str(int32_t v) { char b[16]; sprintf(b, "%d", v); return s_new(b, (int)strlen(b)); }
static double s_val(str s) {
	char b[160]; const char *p = s ? s->d : ""; int n = 0, k = 0; double r;
	while (*p == ' ' || *p == 9) p++;
	if (*p == '-' || *p == '+') b[n++] = *p++;
	while (*p >= '0' && *p <= '9') { if (n < 70) b[n++] = *p; p++; k++; }
	if (*p == '.') { b[n++] = *p++; while (*p >= '0' && *p <= '9') { if (n < 140) b[n++] = *p; p++; k++; } }
	if (k && (*p == 'e' || *p == 'E')) {
		const char *q = p + 1;
		if (*q == '-' || *q == '+') q++;
		if (*q >= '0' && *q <= '9') { b[n++] = 'e'; p++; while (p <= q || (*p >= '0' && *p <= '9')) { if (n < 150) b[n++] = *p; p++; } }
	}
	b[n] = 0;
	r = k ? strtod(b, 0) : 0;
	s_drop(s);
	return r;
}

static void s_print(str s) { if (s) fwrite(s->d, 1, s->len, stdout); s_drop(s); }
static void i_print(int32_t v) { printf("%d", v); }
static void f_print(float v) { char b[64]; ffmt(v, b); fputs(b, stdout); }
static void d_print(double v) { char b[64]; dfmt(v, b); fputs(b, stdout); }
static void x_nl(void) { putchar('\n'); }
static void i_drop(int32_t v) { (void)v; }
static void f_drop(float v) { (void)v; }
static void d_drop(double v) { (void)v; }
static void x_end(void) { fflush(stdout); exit(0); }

static str s_input(void) {
	static char b[4096]; int c, n = 0;
	fflush(stdout);
	while ((c = getchar()) != EOF && c != '\n') if (c != '\r' && n < 4000) b[n++] = (char)c;
	if (c == EOF && !n) fail("Input past end");
	return s_new(b, n);
}

/* arithmetic */
static int32_t i_add(int32_t a, int32_t b) { return (int32_t)((uint32_t)a + (uint32_t)b); }
static int32_t i_sub(int32_t a, int32_t b) { return (int32_t)((uint32_t)a - (uint32_t)b); }
static int32_t i_mul(int32_t a, int32_t b) { return (int32_t)((uint32_t)a * (uint32_t)b); }
static int32_t i_neg(int32_t a) { return i_sub(0, a); }
static int32_t i_abs(int32_t a) { return a < 0 ? i_neg(a) : a; }
static int32_t i_sgn(int32_t a) { return (a > 0) - (a < 0); }
static int32_t i_not(int32_t a) { return ~a; }
static int32_t i_and(int32_t a, int32_t b) { return a & b; }
static int32_t i_or(int32_t a, int32_t b) { return a | b; }
static int32_t i_xor(int32_t a, int32_t b) { return a ^ b; }
static int32_t i_idiv(int32_t a, int32_t b) { if (!b) fail("Division by zero"); return b == -1 ? i_neg(a) : a / b; }
static int32_t i_mod(int32_t a, int32_t b) { if (!b) fail("Division by zero"); return b == -1 ? 0 : a % b; }
static int32_t x_check(int32_t i, int32_t n) { if ((uint32_t)i > (uint32_t)n) fail("Subscript out of range"); return i; }
static void bound(int32_t i, int32_t n) { if ((uint32_t)i > (uint32_t)n) fail("Subscript out of range"); }

#define FLOATS(t, T) \
	static T t##_add(T a, T b) { return a + b; } \
	static T t##_sub(T a, T b) { return a - b; } \
	static T t##_mul(T a, T b) { return a * b; } \
	static T t##_div(T a, T b) { if (b == 0) fail("Division by zero"); return a / b; } \
	static T t##_neg(T a) { return -a; } \
	static T t##_abs(T a) { return a < 0 ? -a : a; }
FLOATS(f, float) FLOATS(d, double)
static int32_t d_sgn(double a) { return (a > 0) - (a < 0); }
static double d_int(double a) { return floor(a); }
static double d_fix(double a) { return trunc(a); }
static double d_atn(double a) { return atan(a); }
static double d_exp(double a) { return exp(a); }
static double d_log(double a) { if (!(a > 0)) fail("Illegal function call"); return log(a); }
static double d_sqr(double a) { if (a < 0) fail("Illegal function call"); return sqrt(a); }
static double far_(double a) { if (!(fabs(a) < 9223372036854775808.0)) fail("Illegal function call"); return a; }
static double d_sin(double a) { return sin(far_(a)); }
static double d_cos(double a) { return cos(far_(a)); }
static double d_tan(double a) { return tan(far_(a)); }
static double d_pow(double a, double b) {
	if (a == 0 && b < 0) fail("Division by zero");
	if (a < 0 && b != floor(b)) fail("Illegal function call");
	return pow(a, b);
}
static double x_i2d(int32_t a) { return a; }
static double x_f2d(float a) { return a; }
static float x_d2f(double a) { return (float)a; }
static int32_t x_d2i(double a) {
	a = nearbyint(a);
	if (!(a >= -2147483648.0 && a <= 2147483647.0)) fail("Overflow");
	return (int32_t)a;
}
static double d_input(void) { return s_val(s_input()); }
static int32_t i_input(void) { return x_d2i(d_input()); }

static uint32_t seed = 327680;
static uint32_t x_rnd(void) { return seed = seed * 1664525u + 1013904223u; }
static double d_rnd(void) { return (x_rnd() >> 1) / 2147483648.0; }
static float f_rnd(void) { return (x_rnd() >> 8) / 16777216.0f; }
static void x_randomize(int32_t n) { seed = (uint32_t)n; }
static int32_t x_clock(void) { return (int32_t)time(0); }
static double x_timer(void) { return (double)clock() / CLOCKS_PER_SEC; }

/* GOSUB */
static int gs[65536], gsp;
static void gosub(int k) { if (gsp == 65536) fail("Out of stack space"); gs[gsp++] = k; }
static int gosub_pop(int base) { if (gsp == base) fail("RETURN without GOSUB"); return gs[--gsp]; }

#else

static double d_read(void) {
	if (data[dptr].tag) fail(data[dptr].tag == 1 ? "Type mismatch in DATA" : "Out of DATA");
	return D(data[dptr++].bits);
}
static str s_read(void) {
	if (data[dptr].tag != 1) fail(data[dptr].tag ? "Out of DATA" : "Type mismatch in DATA");
	return data[dptr++].s;
}

#endif
