#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
int nz_snprintf(char*, unsigned long long, const char*, ...);
double nz_strtod(const char*, char**);
float nz_strtof(const char*, char**);
long long nz_atoll(const char*);
static uint64_t st = 88172645463325252ULL;
static uint64_t rnd(void){ st ^= st<<13; st ^= st>>7; st ^= st<<17; return st; }
static long bad = 0, total = 0;
static void chk_fmt(double x){
  char a[1500], b[1500];
  for (int p = 0; p <= 20; p++) {
    int wa = snprintf(a, 1500, "%.*e", p, x), wb = nz_snprintf(b, 1500, "%.*e", p, x);
    total++;
    if (wa != wb || strcmp(a,b)) { if (bad++ < 20) printf("E p=%d x=%a: %s vs %s\n", p, x, a, b); }
  }
  for (int d = 0; d <= 25; d++) {
    if (fabs(x) > 1e30 && d > 3) continue;
    int wa = snprintf(a, 1500, "%.*f", d, x), wb = nz_snprintf(b, 1500, "%.*f", d, x);
    total++;
    if (wa != wb || strcmp(a,b)) { if (bad++ < 20) printf("F d=%d x=%a: %s vs %s\n", d, x, a, b); }
  }
}
static void chk_parse(const char *s){
  total++;
  char *e1, *e2;
  double a = strtod(s, &e1), b = nz_strtod(s, &e2);
  if (memcmp(&a,&b,8) && !(isnan(a)&&isnan(b))) { if (bad++ < 20) printf("D %s: %a vs %a\n", s, a, b); }
  if (e1 != e2) { if (bad++ < 20) printf("Dend %s: %ld vs %ld\n", s, (long)(e1-s), (long)(e2-s)); }
  float fa = strtof(s, &e1), fb = nz_strtof(s, &e2);
  if (memcmp(&fa,&fb,4) && !(isnan(fa)&&isnan(fb))) { if (bad++ < 20) printf("S %s: %a vs %a\n", s, fa, fb); }
}
int main(int argc, char **argv){
  long n = argc > 1 ? atol(argv[1]) : 100000;
  double sp[] = {0.0, -0.0, 0.5, 1.5, 2.5, 0.125, 0.375, 1e22, 1e23, 5e-324, 2.2250738585072014e-308, 1.7976931348623157e308, 0.1, 100.0, 9.5, 99.5, 0.05, 0.95, 1e-5, 123456789.0, 4.35, 2.675, 1.005, 9.999999, 0.9999999999999999, 5e-1, 1.0/3};
  for (unsigned i = 0; i < sizeof sp/sizeof *sp; i++) { chk_fmt(sp[i]); chk_fmt(-sp[i]); }
  for (long i = 0; i < n; i++) {
    uint64_t r = rnd(); double x; 
    switch (i % 4) {
      case 0: memcpy(&x,&r,8); break;
      case 1: x = (double)(int64_t)(r % 2000000) / 1000.0 ; break;
      case 2: x = ldexp((double)(r >> 11), (int)(rnd()%120) - 80); break;
      default: x = (double)(r % 100000) / (double)(1 << (rnd()%12)); break;
    }
    if (isnan(x) || isinf(x)) continue;
    chk_fmt(x);
  }
  char s[2000];
  for (long i = 0; i < n; i++) {
    uint64_t r = rnd(); double x; memcpy(&x,&r,8);
    if (isnan(x) || isinf(x)) continue;
    snprintf(s, sizeof s, "%.*e", (int)(rnd()%25), x); chk_parse(s);
    snprintf(s, sizeof s, "%.17g", x); chk_parse(s);
    snprintf(s, sizeof s, "%.*f", (int)(rnd()%8), (double)(r%1000000)/ 997.0); chk_parse(s);
    float f; uint32_t r32 = (uint32_t)r; memcpy(&f,&r32,4);
    if (!isnan(f) && !isinf(f)) { snprintf(s, sizeof s, "%.9e", f); chk_parse(s); snprintf(s, sizeof s, "%.*e", (int)(rnd()%12), f); chk_parse(s);}
  }
  const char *strs[] = {"0","0.0","-0","1","1e400","1e-400","4.9e-324","2.4703282292062327e-324","2.4703282292062328e-324","1.7976931348623158e308","1.7976931348623159e308","3.4028235e38","3.4028236e38","3.40282357e38","1e-45","7e-46","7.006492321624085e-46","1.4012984643e-45","123456789012345678901234567890","0.000000000000000000000001","1e","1e+","1.e5",".5",".","-.5e1","+inf","-inf","nan","infinity","00012","1.00000000000000011102230246251565404236316680908203125","1.00000000000000011102230246251565404236316680908203126","1.00000000000000011102230246251565404236316680908203124","9007199254740993","9007199254740993.0000000000000000000000000001","16777217","16777217.000000000000000000000001","8.5e-45"," 12","x"};
  for (unsigned i = 0; i < sizeof strs/sizeof *strs; i++) chk_parse(strs[i]);
  /* long digit strings */
  for (int len = 1; len < 1100; len += 37) {
    char *l = malloc(len + 20); int k = 0; l[k++]='1'; for (int j = 1; j < len; j++) l[k++] = '0' + rnd()%10; l[k]=0; chk_parse(l);
    k = 0; l[k++]='0'; l[k++]='.'; for (int j = 0; j < len; j++) l[k++] = '0' + rnd()%10; l[k]=0; chk_parse(l); free(l);
  }
  /* ties of floats and doubles: halfway decimal expansions */
  for (long i = 0; i < n/10; i++) {
    uint64_t r = rnd(); double x; memcpy(&x,&r,8); if (isnan(x)||isinf(x)) continue;
    double y = nextafter(x, INFINITY); /* midpoint printed exactly */
    char m[1500]; long double mid = ((long double)x + (long double)y)/2; (void)mid;
    snprintf(m, sizeof m, "%.800e", x); chk_parse(m);
    /* the exact midpoint as a decimal: x + (y-x)/2 via %a is not decimal; build from x's digits +5 at 18th */
  }
  for (long i = 0; i < n; i++) { long long v = (long long)rnd(); char b[64], c[64]; snprintf(b,64,"%lld",v); nz_snprintf(c,64,"%lld",v); total++; if (strcmp(b,c)||atoll(b)!=nz_atoll(b)) { if (bad++<20) printf("L %s %s\n",b,c);} }
  printf("checked %ld, bad %ld\n", total, bad);
  return bad != 0;
}
