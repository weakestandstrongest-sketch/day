// mitsume-v1-nano（Apache-2.0, sizumita）の言語モデルを動かす。重みの形から自分で書いたもの。
// 打つたびに少しずつ伸びる文を木で持ち、同じ書き出しの計算は1回だけにする。
#include "hibilm.h"
#include <fcntl.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#if defined(__ARM_NEON)
#include <arm_neon.h>
#endif
#if defined(__APPLE__) && defined(__aarch64__)
#include <sys/sysctl.h>
#define FAST 1
#elif defined(__linux__) && defined(__aarch64__)
#include <sys/auxv.h>
#define FAST 1
#endif

enum { D = 512, LAYERS = 6, HEADS = 8, HD = 64, KV = 2, KD = KV * HD, TAIL = 64, HEADV = 3072, TAILV = 4387, VOCAB = HEADV + TAILV, OFF = 5, BOS = 2, UNK = 1, FFM = 640, SLOTS = 1200, NODES = 20000, DEEP = 220 };

typedef struct { int rows, cols; const float *s; const int8_t *w; } Mat;
typedef struct { int32_t parent, child, next, slot, depth; uint16_t tok; float lp; } Node;
// 覚えておく途中の計算は、半分の大きさ（16ビット）で持つ
#if defined(__aarch64__)
typedef __fp16 half;
#else
typedef float half;
#endif
typedef struct { half k[LAYERS][KD], v[LAYERS][KD], h[D]; float z; } Slot;
struct HibiLM {
    void *base; size_t size;
    const uint32_t *cps; const uint16_t *ids; int ncp; // 字の番号は、小さい順
    Mat head, tail, proj, qkv[2], out[2], gate[LAYERS], up[LAYERS], down[LAYERS];
    const float *ln1[LAYERS], *ln2[LAYERS], *norm;
    float cs[DEEP][HD / 2], sn[DEEP][HD / 2];
    Node *nodes; Slot *slots; int nnode, nslot, count;
};

static inline int32_t dot(const int8_t *w, const int16_t *x, int n) {
#if defined(__ARM_NEON)
    int32x4_t a = vdupq_n_s32(0), b = a, c = a, d = a;
    for (int i = 0; i < n; i += 16) {
        int8x16_t q = vld1q_s8(w + i); int16x8_t l = vmovl_s8(vget_low_s8(q)), h = vmovl_s8(vget_high_s8(q)), y = vld1q_s16(x + i), z = vld1q_s16(x + i + 8);
        a = vmlal_s16(a, vget_low_s16(l), vget_low_s16(y)); b = vmlal_s16(b, vget_high_s16(l), vget_high_s16(y));
        c = vmlal_s16(c, vget_low_s16(h), vget_low_s16(z)); d = vmlal_s16(d, vget_high_s16(h), vget_high_s16(z));
    }
    a = vaddq_s32(vaddq_s32(a, b), vaddq_s32(c, d)); return vgetq_lane_s32(a, 0) + vgetq_lane_s32(a, 1) + vgetq_lane_s32(a, 2) + vgetq_lane_s32(a, 3);
#else
    int32_t a = 0; for (int i = 0; i < n; i++) a += (int32_t)w[i] * x[i]; return a;
#endif
}
static float fdot(const float *a, const float *b, int n) {
#if defined(__ARM_NEON)
    float32x4_t p = vdupq_n_f32(0), q = p, r = p, t = p;
    for (int i = 0; i < n; i += 16) { p = vmlaq_f32(p, vld1q_f32(a + i), vld1q_f32(b + i)); q = vmlaq_f32(q, vld1q_f32(a + i + 4), vld1q_f32(b + i + 4)); r = vmlaq_f32(r, vld1q_f32(a + i + 8), vld1q_f32(b + i + 8)); t = vmlaq_f32(t, vld1q_f32(a + i + 12), vld1q_f32(b + i + 12)); }
    p = vaddq_f32(vaddq_f32(p, q), vaddq_f32(r, t)); return vgetq_lane_f32(p, 0) + vgetq_lane_f32(p, 1) + vgetq_lane_f32(p, 2) + vgetq_lane_f32(p, 3);
#else
    float s[16] = {0}, o = 0; for (int i = 0; i < n; i += 16) for (int j = 0; j < 16; j++) s[j] += a[i + j] * b[i + j];
    for (int j = 0; j < 16; j++) o += s[j];
    return o;
#endif
}
#if FAST
/// 1度に16個ずつ掛けて足す命令（A13 から）。x は上7ビットと下7ビットに分けてあり、答えは dot と同じ。4行ずつまとめて、x を読む回数を減らす
__attribute__((target("dotprod"))) static void rows(const Mat *m, const int8_t *hi, const int8_t *lo, float back, float *y) {
    int n = m->cols, r = 0;
    for (; r + 4 <= m->rows; r += 4) {
        const int8_t *w = m->w + (size_t)r * n, *w1 = w + n, *w2 = w1 + n, *w3 = w2 + n; int32x4_t a = vdupq_n_s32(0), b = a, c = a, d = a, e = a, f = a, g = a, h = a;
        for (int i = 0; i < n; i += 16) {
            int8x16_t u = vld1q_s8(hi + i), l = vld1q_s8(lo + i), p = vld1q_s8(w + i), q = vld1q_s8(w1 + i), s = vld1q_s8(w2 + i), t = vld1q_s8(w3 + i);
            a = vdotq_s32(a, p, u); b = vdotq_s32(b, q, u); c = vdotq_s32(c, s, u); d = vdotq_s32(d, t, u);
            e = vdotq_s32(e, p, l); f = vdotq_s32(f, q, l); g = vdotq_s32(g, s, l); h = vdotq_s32(h, t, l);
        }
        int32x4_t up = vpaddq_s32(vpaddq_s32(a, b), vpaddq_s32(c, d)), dn = vpaddq_s32(vpaddq_s32(e, f), vpaddq_s32(g, h));
        vst1q_f32(y + r, vmulq_n_f32(vmulq_f32(vcvtq_f32_s32(vaddq_s32(vshlq_n_s32(up, 7), dn)), vld1q_f32(m->s + r)), back));
    }
    for (; r < m->rows; r++) { const int8_t *w = m->w + (size_t)r * n; int32_t o = 0; for (int i = 0; i < n; i++) o += w[i] * (hi[i] * 128 + lo[i]); y[r] = (float)o * m->s[r] * back; }
}
#if defined(__APPLE__)
static int probe(int *v, size_t *n) { return sysctlbyname("hw.optional.arm.FEAT_DotProd", v, n, NULL, 0) == 0; }
#else
static int probe(int *v, size_t *n) { (void)n; *v = (getauxval(AT_HWCAP) & (1 << 20)) != 0; return 1; }
#endif
static int quick(void) { static int q = -1; if (q < 0) { int v = 0; size_t n = sizeof v; q = probe(&v, &n) && v; } return q; }
#endif
static float hdot(const float *a, const half *b, int n) {
#if defined(__aarch64__)
    float32x4_t p = vdupq_n_f32(0), q = p, r = p, t = p;
    for (int i = 0; i < n; i += 16) {
        float16x8_t u = vld1q_f16(b + i), v = vld1q_f16(b + i + 8);
        p = vmlaq_f32(p, vld1q_f32(a + i), vcvt_f32_f16(vget_low_f16(u))); q = vmlaq_f32(q, vld1q_f32(a + i + 4), vcvt_f32_f16(vget_high_f16(u)));
        r = vmlaq_f32(r, vld1q_f32(a + i + 8), vcvt_f32_f16(vget_low_f16(v))); t = vmlaq_f32(t, vld1q_f32(a + i + 12), vcvt_f32_f16(vget_high_f16(v)));
    }
    return vaddvq_f32(vaddq_f32(vaddq_f32(p, q), vaddq_f32(r, t)));
#else
    return fdot(a, b, n);
#endif
}
static void keep(half *to, const float *x, int n) { for (int i = 0; i < n; i++) to[i] = (half)x[i]; }
/// y = W x（重みは8ビット、x は計算のときだけ14ビットに丸める）
static void mul(const Mat *m, const float *x, float *y) {
    float top = 1e-9f; for (int i = 0; i < m->cols; i++) { float a = fabsf(x[i]); if (a > top) top = a; }
    int16_t q[FFM]; float u = 8191.f / top, back = top / 8191.f;
    for (int i = 0; i < m->cols; i++) { float a = x[i] * u; q[i] = (int16_t)(a < 0 ? a - 0.5f : a + 0.5f); }
#if FAST
    if (quick()) { int8_t hi[FFM], lo[FFM]; for (int i = 0; i < m->cols; i++) { int a = (q[i] + 64) >> 7; hi[i] = (int8_t)a; lo[i] = (int8_t)(q[i] - a * 128); } rows(m, hi, lo, back, y); return; }
#endif
    for (int r = 0; r < m->rows; r++) y[r] = (float)dot(m->w + (size_t)r * m->cols, q, m->cols) * m->s[r] * back;
}
static void rms(const float *x, const float *w, float *y) { float s = fdot(x, x, D) / D, r = 1.f / sqrtf(s + 1e-6f); for (int i = 0; i < D; i++) y[i] = x[i] * r * w[i]; }
static void rope(const HibiLM *m, int at, float *x) {
    const float *c = m->cs[at], *s = m->sn[at];
    for (int i = 0; i < HD / 2; i++) { float a = x[i], b = x[i + HD / 2]; x[i] = a * c[i] - b * s[i]; x[i + HD / 2] = a * s[i] + b * c[i]; }
}
static void embed(const HibiLM *m, int t, float *x) {
    if (t < HEADV) { const int8_t *w = m->head.w + (size_t)t * D; float s = m->head.s[t]; for (int i = 0; i < D; i++) x[i] = w[i] * s; return; }
    t -= HEADV; memset(x, 0, sizeof(float) * D); const int8_t *w = m->tail.w + (size_t)t * TAIL;
    for (int j = 0; j < TAIL; j++) { float a = w[j] * m->tail.s[t] * m->proj.s[j]; const int8_t *p = m->proj.w + (size_t)j * D; for (int i = 0; i < D; i++) x[i] += a * p[i]; }
}
static float logit(const HibiLM *m, int t, const half *h) { float x[D]; embed(m, t, x); return hdot(x, h, D); }

/// 1字ぶんの計算
static int eval(HibiLM *m, int n) {
    Node *nd = &m->nodes[n]; if (nd->slot >= 0) return 1;
    if (m->nslot >= SLOTS || nd->depth >= DEEP) return 0;
    if (nd->parent >= 0 && m->nodes[nd->parent].slot < 0) return 0;
    Slot *path[DEEP]; int len = nd->depth + 1, at = nd->parent; Slot *me = &m->slots[m->nslot];
    path[len - 1] = me; for (int i = len - 2; i >= 0; i--) { path[i] = &m->slots[m->nodes[at].slot]; at = m->nodes[at].parent; }
    float x[D], a[D], qkv[D + 2 * KD], y[D], o[D], g[FFM], u[FFM], p[DEEP];
    embed(m, nd->tok, x);
    for (int l = 0; l < LAYERS; l++) {
        rms(x, m->ln1[l], a); mul(&m->qkv[l & 1], a, qkv);
        for (int h = 0; h < HEADS; h++) rope(m, nd->depth, qkv + h * HD);
        for (int h = 0; h < KV; h++) rope(m, nd->depth, qkv + D + h * HD);
        keep(me->k[l], qkv + D, KD); keep(me->v[l], qkv + D + KD, KD);
        memset(o, 0, sizeof o);
        for (int h = 0; h < HEADS; h++) {
            int k = h / (HEADS / KV) * HD; float top = -1e30f, sum = 0, *to = o + h * HD;
            for (int i = 0; i < len; i++) { p[i] = hdot(qkv + h * HD, path[i]->k[l] + k, HD) * 0.125f; if (p[i] > top) top = p[i]; }
            for (int i = 0; i < len; i++) { p[i] = expf(p[i] - top); sum += p[i]; }
            for (int i = 0; i < len; i++) { float c = p[i] / sum; const half *v = path[i]->v[l] + k; for (int j = 0; j < HD; j++) to[j] += c * v[j]; }
        }
        mul(&m->out[l & 1], o, y); for (int i = 0; i < D; i++) x[i] += y[i];
        rms(x, m->ln2[l], a); mul(&m->gate[l], a, g); mul(&m->up[l], a, u);
        int f = m->gate[l].rows; for (int i = 0; i < f; i++) g[i] = g[i] / (1.f + expf(-g[i])) * u[i];
        mul(&m->down[l], g, y); for (int i = 0; i < D; i++) x[i] += y[i];
    }
    rms(x, m->norm, a); keep(me->h, a, D);
    static _Thread_local float all[VOCAB]; float t[TAIL]; mul(&m->head, a, all); mul(&m->proj, a, t); mul(&m->tail, t, all + HEADV);
    float top = -1e30f; for (int i = 0; i < VOCAB; i++) if (all[i] > top) top = all[i];
    double s = 0; for (int i = 0; i < VOCAB; i++) { float e = all[i] - top; if (e > -18) s += expf(e); }
    me->z = top + (float)log(s); nd->slot = m->nslot++; m->count++; return 1;
}

static int token(const HibiLM *m, uint32_t cp) { int a = 0, b = m->ncp - 1; while (a <= b) { int c = (a + b) / 2; if (m->cps[c] == cp) return m->ids[c]; if (m->cps[c] < cp) a = c + 1; else b = c - 1; } return UNK; }
int32_t hlm_step(HibiLM *m, int32_t n, uint32_t cp, float *lp) {
    if (n < 0 || n >= m->nnode) return -1;
    int t = token(m, cp);
    for (int c = m->nodes[n].child; c >= 0; c = m->nodes[c].next) if (m->nodes[c].tok == t) { *lp = m->nodes[c].lp; return c; }
    if (m->nnode >= NODES || !eval(m, n)) return -1;
    Node *p = &m->nodes[n]; const Slot *s = &m->slots[p->slot]; int c = m->nnode++;
    m->nodes[c] = (Node){ n, -1, p->child, -1, p->depth + 1, (uint16_t)t, logit(m, t, s->h) - s->z - (t == UNK ? 8.f : 0.f) }; p->child = c;
    *lp = m->nodes[c].lp; return c;
}
int32_t hlm_used(const HibiLM *m) { return m->nslot; }
int32_t hlm_count(const HibiLM *m) { return m->count; }
int32_t hlm_room(const HibiLM *m) { int a = SLOTS - m->nslot, b = (NODES - m->nnode) / 12; return a < b ? a : b; }
void hlm_clear(HibiLM *m) { m->nslot = 0; m->nnode = 1; m->nodes[0] = (Node){ -1, -1, -1, -1, 0, BOS, 0 }; }

typedef struct { const uint8_t *p, *end; } Cur;
static const void *take(Cur *c, size_t n) { const void *r = c->p; n = (n + 63) & ~(size_t)63; if ((size_t)(c->end - c->p) < n) { c->p = c->end; return NULL; } c->p += n; return r; }
static int mat(Cur *c, Mat *m, int rows, int cols) { m->rows = rows; m->cols = cols; m->s = take(c, sizeof(float) * rows); m->w = take(c, (size_t)rows * cols); return m->s && m->w; }
HibiLM *hlm_open(const char *path) {
    int f = open(path, O_RDONLY); if (f < 0) return NULL;
    struct stat st; if (fstat(f, &st) || st.st_size < 4096) { close(f); return NULL; }
    void *b = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, f, 0); close(f); if (b == MAP_FAILED) return NULL;
    HibiLM *m = calloc(1, sizeof *m); if (!m) { munmap(b, st.st_size); return NULL; } m->base = b; m->size = st.st_size;
    Cur c = { b, (const uint8_t *)b + st.st_size }; const uint32_t *h = take(&c, 64); int ok = h[0] == 0x314d4c48; m->ncp = (int)h[1]; // "HLM1"
    ok = ok && m->ncp > 0 && m->ncp < VOCAB; if (ok) { m->cps = take(&c, 4 * (size_t)m->ncp); m->ids = take(&c, 2 * (size_t)m->ncp); ok = m->cps && m->ids; }
    ok = ok && mat(&c, &m->head, HEADV, D) && mat(&c, &m->tail, TAILV, TAIL) && mat(&c, &m->proj, TAIL, D);
    for (int i = 0; ok && i < 2; i++) ok = mat(&c, &m->qkv[i], D + 2 * KD, D) && mat(&c, &m->out[i], D, D);
    for (int i = 0; ok && i < LAYERS; i++) { int f = i == 2 ? 576 : 640; ok = mat(&c, &m->gate[i], f, D) && mat(&c, &m->up[i], f, D) && mat(&c, &m->down[i], D, f) && (m->ln1[i] = take(&c, 4 * D)) && (m->ln2[i] = take(&c, 4 * D)); }
    ok = ok && (m->norm = take(&c, 4 * D)); m->nodes = malloc(sizeof(Node) * NODES); m->slots = malloc(sizeof(Slot) * SLOTS);
    if (!ok || !m->nodes || !m->slots) { hlm_close(m); return NULL; }
    for (int t = 0; t < DEEP; t++) for (int i = 0; i < HD / 2; i++) { double a = t * pow(10000, -2.0 * i / HD); m->cs[t][i] = (float)cos(a); m->sn[t][i] = (float)sin(a); }
    hlm_clear(m); return m;
}
void hlm_close(HibiLM *m) { if (!m) return; munmap(m->base, m->size); free(m->nodes); free(m->slots); free(m); }
