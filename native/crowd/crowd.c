/* Crowd: every man on the field as a body of his own (Game Design 3.4a).
 *
 * Each man is a capsule (a disc for a man on foot, a long one for a horse) that no other
 * body may overlap. Each step he walks toward the place his group gives him, as fast as his
 * pace allows; bodies that would overlap are pushed apart; and wherever two enemy bodies
 * touch, the edge of each man that is touched (front, side or rear, by the angle of the touch
 * to the way he faces) is counted. Fighting happens only there.
 *
 * Plain C against Godot's GDExtension interface, so it runs fast with tens of thousands of
 * men. The same steps give the same result every time (no randomness, a fixed order).
 */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "gdextension_interface.h"
#define GRID_WALL 5.0f    /* m: a tie longer than this (still closing up into a new shape) is no wall yet (the grid, below) */
#define GAP_R 10.0f   /* m: a routed group's one gap is this wide each side of its middle (found 12 Dec 2026: drawn to one square, the men funnelled to a point, one or two abreast. Found 15 Dec 2026, riders attacked front and back made to flee: 3 m a side, 280 of 400 jammed in it for good, horses unable to turn in the knot; 10 m, all out in 45 s) */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#undef near
#undef far
/* (timing, for the frame-rate checks) */
static double prof_t[12]; static double prof_n[8];   /* (prof_n: spare counters for a timing check) */
static int64_t prof_now(void) { LARGE_INTEGER t; QueryPerformanceCounter(&t); return t.QuadPart; }

/* ------------------------------------------------------------------ the helpers (threads)
 * A step's work is split into tasks that touch disjoint men, so it gives the same result
 * however many threads run them, and in whatever order. */
typedef void (*TaskFn)(void *ctx, int t);
#define POOL_MAX 15
#define POOL_SPIN 40000   /* (a helper keeps watching this many turns, some tens of microseconds, before he sleeps: waking a sleeping thread costs more than a step's part) */
static struct {
	HANDLE th[POOL_MAX], go[POOL_MAX];
	volatile LONG sleeping[POOL_MAX];
	int n, ready; volatile LONG next, quit, gen, busy; int count; TaskFn fn; void *ctx;
} pool;
static void pool_run(void) {
	for (;;) {
		LONG t = InterlockedIncrement(&pool.next) - 1;
		if (t >= pool.count) break;
		pool.fn(pool.ctx, (int)t);
	}
}
static DWORD WINAPI pool_worker(LPVOID p) {
	int w = (int)(intptr_t)p;
	LONG seen = 0;
	for (;;) {
		/* wait for new work: watch a while, then sleep */
		int s = 0;
		while (pool.gen == seen && !pool.quit && s < POOL_SPIN) { YieldProcessor(); s++; }
		if (pool.gen == seen && !pool.quit) {
			InterlockedExchange(&pool.sleeping[w], 1);
			if (pool.gen == seen && !pool.quit) WaitForSingleObject(pool.go[w], INFINITE);
			InterlockedExchange(&pool.sleeping[w], 0);
			continue;   /* (woken, maybe by an old signal: look again) */
		}
		if (pool.quit) break;
		seen = pool.gen;
		pool_run();
		InterlockedDecrement(&pool.busy);
	}
	return 0;
}
static void pool_start(void) {
	if (pool.ready) return;
	pool.ready = 1;
	SYSTEM_INFO si; GetSystemInfo(&si);
	int n = (int)si.dwNumberOfProcessors - 1;
	if (n > POOL_MAX) n = POOL_MAX;
	if (n > 7) n = 7;   /* (more gains little: the work is a few ms, and Godot's own threads need cores too) */
	{ char *e = getenv("CROWD_HELPERS"); if (e) { n = atoi(e); if (n < 0) n = 0; if (n > POOL_MAX) n = POOL_MAX; } }   /* (tests: the same result with any number) */
	pool.gen = 0; pool.busy = 0;
	for (int w = 0; w < n; w++) {
		pool.go[w] = CreateEventA(NULL, FALSE, FALSE, NULL);
		pool.sleeping[w] = 0;
		pool.th[w] = CreateThread(NULL, 0, pool_worker, (LPVOID)(intptr_t)w, 0, NULL);
		if (!pool.th[w]) { CloseHandle(pool.go[w]); break; }
		pool.n = w + 1;
	}
}
static void pool_stop(void) {
	if (!pool.ready) return;
	InterlockedExchange(&pool.quit, 1);
	for (int w = 0; w < pool.n; w++) SetEvent(pool.go[w]);
	if (pool.n) WaitForMultipleObjects(pool.n, pool.th, TRUE, 2000);
	for (int w = 0; w < pool.n; w++) { CloseHandle(pool.th[w]); CloseHandle(pool.go[w]); }
	pool.n = 0; pool.ready = 0; pool.quit = 0;
}
/* run fn(ctx, t) for t in 0..count-1, spread over the helpers and this thread */
static void par_for(int count, TaskFn fn, void *ctx) {
	if (count <= 0) return;
	pool_start();
	if (pool.n <= 0 || count < 2) { for (int t = 0; t < count; t++) fn(ctx, t); return; }
	pool.fn = fn; pool.ctx = ctx; pool.count = count;
	InterlockedExchange(&pool.next, 0);
	InterlockedExchange(&pool.busy, pool.n);
	InterlockedIncrement(&pool.gen);   /* (a full barrier: the work above is seen before the new number) */
	for (int w = 0; w < pool.n; w++) if (pool.sleeping[w]) SetEvent(pool.go[w]);
	pool_run();
	int s = 0;
	while (pool.busy > 0) { if (++s < POOL_SPIN) YieldProcessor(); else SwitchToThread(); }
}

#define EXPORT __declspec(dllexport)
#define PI_F 3.14159265f

/* ------------------------------------------------------------------ Godot's functions */
static GDExtensionClassLibraryPtr g_lib;
static GDExtensionInterfaceStringNameNewWithLatin1Chars sn_new;
static GDExtensionInterfaceStringNewWithLatin1Chars s_new;
static GDExtensionInterfaceClassdbConstructObject2 construct_obj;
static GDExtensionInterfaceObjectSetInstance set_instance;
static GDExtensionInterfaceClassdbRegisterExtensionClass6 reg_class;
static GDExtensionInterfaceClassdbRegisterExtensionClassMethod reg_method;
static GDExtensionInterfaceGetVariantFromTypeConstructor vfrom_get;
static GDExtensionInterfaceGetVariantToTypeConstructor vto_get;
static GDExtensionInterfaceVariantGetPtrBuiltinMethod bm_get;
static GDExtensionInterfaceVariantGetPtrConstructor ctor_get;
static GDExtensionInterfaceVariantGetPtrDestructor dtor_get;
static GDExtensionInterfacePackedFloat32ArrayOperatorIndex pfa_index;
static GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst pfa_index_c;
static GDExtensionInterfaceVariantGetType var_type;

static GDExtensionPtrBuiltInMethod pfa_size_fn, pfa_resize_fn;
static GDExtensionPtrConstructor pfa_ctor;
static GDExtensionPtrDestructor pfa_dtor;
static GDExtensionVariantFromTypeConstructorFunc pfa_to_var;
static GDExtensionTypeFromVariantConstructorFunc var_to_pfa, var_to_int, var_to_float;

typedef struct { _Alignas(8) uint8_t d[8]; } SN;    /* StringName */
typedef struct { _Alignas(8) uint8_t d[8]; } STR;   /* String */
typedef struct { _Alignas(8) uint8_t d[16]; } PFA;  /* PackedFloat32Array */

static SN sn_class, sn_parent, sn_empty;

static SN mk_sn(const char *s) { SN r; sn_new(&r, s, 1); return r; }

static int64_t pfa_size(const void *a) { int64_t r = 0; pfa_size_fn((void *)a, NULL, &r, 0); return r; }
static const float *pfa_read(const void *a, int64_t *n) {
	*n = pfa_size(a);
	return *n > 0 ? pfa_index_c(a, 0) : NULL;
}
static float *pfa_out(void *a, int64_t n) {
	int64_t nn = n, r = 0;
	const void *args[1] = { &nn };
	pfa_resize_fn(a, args, &r, 1);
	return n > 0 ? pfa_index(a, 0) : NULL;
}

/* ------------------------------------------------------------------ the bodies */
enum { M_SLOTS = 0, M_WORLD = 1, M_SURGE = 2, M_FLEE = 3, M_HOLD = 4 };
enum { E_FRONT = 0, E_SIDE = 1, E_REAR = 2 };

typedef struct {
	int used, side, kind, n, cap;
	float rad, half, mass;
	float *x, *y, *f;          /* bodies: place and facing */
	float *tx, *ty, *tf;       /* this step's target */
	uint8_t *fresh;            /* not yet placed: put straight at his place */
	uint8_t *wk;               /* this step, per man: what he wants (3.4e): W_PLACE a place to stop on, W_WAY a way to go */
	float *vpx, *vpy;          /* this step, per man: how fast his place moves (m/s), for W_PLACE */
	float *ix, *iy;            /* this step, per man: the speed his legs meant him to go, keeping clear of friends (his push, for pressure: 3.4d) */
	float *pwx, *pwy; int pwset;   /* his place on the ground last step (M_WORLD: the game sends them each step), for how fast it moves; how many are set */
	uint8_t *hit;              /* last step, per man: enemy men whose front struck his front, side, rear */
	float *sq;                 /* last step, per man: squeeze (3.4d): the shoves on him added up, minus how far they moved him (m) */
	float *vx, *vy, *ox, *oy;  /* per man: how fast he goes (m/s: the one law of motion, 3.4e; set at the end of each step from how far he went, shoves and all), and where he stood at the step's start */
	float *pfx, *pfy, *pr, *cd; /* last step, per man: the force he passes on (N, a vector), the pressure on him (N), and how far he is crushed (s of breath lost; P_BREATH: dead) (3.4d, 11 Dec 2026) */
	float *fs;   /* per man, running away: seconds he has been stuck; FS_FREE: he has let go of his ties to break free (your words, 15 Dec 2026, below grid_hold) */
	float vul[3], pmost; int crushed, nover;   /* last step, the group: how much worse the blows on each edge fall for the pressure (0..1), men crushed to death, the most pressure, men over their crush mark */
	int fexq;                  /* running: the square of its one gap (-1: not chosen yet) */
	int *ln; float *lr, *lm; int lncap, lset, k0;   /* the grid (your drawing, 12 Dec 2026): per man his ties to the man on his right, left, behind, before (-1: none); each tie's length at the places, and the most it may stretch to; built; his first place in the flat lists (-1: not listed) */
	float *fd1; uint8_t *fpass; float gpx, gpy;   /* running: the way out from anywhere (fd: to its one gap first), who is through the gap, where the gap is */
	float gx, gy; int goal;    /* running: the place it gathers at (8.6, 11 Dec 2026) */
	float *fd; int fw, fh, fcap, fset; float fx0, fy0, fcs, fage;   /* the map of the way out over the ground where it broke (flee_map) */
	float *lx, *ly, *lf; int nl, capl;   /* places in the group's own frame */
	float *wx, *wy, *wf; int nw, capw;   /* places on the ground (M_WORLD) */
	float ax, ay, aa, speed, dirx, diry, press, catchup;
	float pax, pay, paa; int pset;   /* the anchor last step (how fast the places move) */
	int files;                 /* men in the front rank (and in the rear rank): only they step up to an enemy */
	int *fbh, *fbs, *frk; uint8_t *ffm; int nfill, capfill;   /* a shape not in rows (0.6: wedge, square, circle): per place the place behind him in his file, the place beside him in his rank, his rank, and 1 if nobody stands ahead of him in his file (a front man); files is -1 then */
	int *drop; int ndrop, capdrop;   /* a listed shape: the places emptied by the last falls, each as numbered when it went (dropped() hands them to the game) */
	int *tfoe; int captfoe;   /* each man: the enemy group he touched in the last step, or -1 (touching(), for the rows per stretch of a shape, 0.6) */
	int mode, tgt, active;
	int astray;                /* a man off his place or a horse turning, last step: its bodies are checked */
	int reshape;               /* steps left in which its places change shape within it (re-forming, the U...): its men keep clear of friends on their places too */
	int nearhorse;             /* this step: an enemy horse group is within reach of his men (only then is backing worked out) */
	int crowded;               /* this step: how many groups of his side are within reach of seeing a bump coming (move) */
	int nbr[8];                /* which (the first 8; more and every man looks) */
	int ok[6], nok;            /* the enemy groups its men may step up to: the one it was sent at, and those it already fights (decided 10 Dec 2026: fights start on purpose) */
	int fleeing;   /* running from the field for good (3.4a C), not falling back: only then do stuck men let go of their ties (flee_free) */
	int quarter;   /* its men turned on their spots to the first enemy to attack it (16 Dec 2026): -1 left, 1 right, 2 about, 0 none */
	int flow, loose, flowing, stepup;  /* engaged foot (3.4b): may press into open ground; loose: out of
	                            * the ranks, every man where he is; men walking in, this step */
	float bx0, by0, bx1, by1;  /* bounds of its bodies, last step */
} Group;

typedef struct { int g, foe; int a[3]; int touched; } Rec;

typedef struct {
	Group *gs; int ng;
	float time;
	/* the whole field, rebuilt each step */
	int total, cap;
	int *mg, *mi;              /* man k -> group, index */
	float *X, *Y, *HX, *HY, *RA, *W; int8_t *S;   /* every body, flat: place, half its length along its facing, radius, mass, side */
	uint8_t *TK;               /* this step: an enemy man already stands on him (riders flow round to one free, 3.4a) */
	int *NP;                   /* this step: the enemy man nearest him at the end of a line of the net that held him, or -1 */
	uint8_t *BK;               /* this step: the ways (8 sectors) a friend stands against him: braced and backed that way, a horse can't push him (3.4e, 12 Dec 2026) */
	float *TKD;                /* this step: how far the nearest enemy stands from him, if within RIDE_TAKEN (else 1e9) */
	float *QA, *QX, *QY;       /* this step, per body: the shoves on him added up, and as one vector (squeeze) */
	float *VX, *VY;            /* each body's speed last step (for seeing a bump coming) */
	float *PX, *PY;            /* where each body means to step this step (before the bodies rule) */
	int *CN; float *CNX, *CNY; uint8_t *CNN;   /* this step, per body: the bodies he touches (up to P_MAXC) and the way to each */
	float *DX, *DY, *LX, *LY, *LX2, *LY2, *LS; /* this step, per body: his own push, the force he passes on (two copies), how much of it the men ahead take */
	uint8_t *AH;               /* this step, per body: held by the enemy: he touches an enemy, or a man who is (3.4d: only the enemy makes pressure) */
	int *HL; int nhl;           /* this step: the bodies the enemy holds, listed (the force passes only among them) */
	int *cell_start, *cell_items; int hcap; float cell;
	int *slot_g; int8_t *slot_e;   /* two contact slots per man: foe group, edge his front strikes (-1 none) */
	int *CX, *CY;              /* each man's cell when the hash was built */
	int *ST, *sorder, *sstart, *slist; int scap, sncap, slcap, nslist, sn_even, sn_odd;   /* stripes of the field (collide) */
	Rec *recs; int nrec, caprec;
} Crowd;

/* one weight table for every body (3.4e rule 9): kg, a man with arms and armour, an archer, horse and rider (estimates, 3.4d) */
static const float P_MASS[3] = { 100.0f, 90.0f, 600.0f };

static void *grow(void *p, int *cap, int need, size_t sz) {
	if (need <= *cap) return p;
	int c = *cap ? *cap : 16;
	while (c < need) c *= 2;
	p = realloc(p, (size_t)c * sz);
	*cap = c;
	return p;
}

static Group *grp(Crowd *c, int g) {
	if (g < 0 || g > 100000) return NULL;
	if (g >= c->ng) {
		int old = c->ng, cap = c->ng;
		c->gs = grow(c->gs, &cap, g + 1, sizeof(Group));
		memset(c->gs + old, 0, (size_t)(cap - old) * sizeof(Group));
		c->ng = cap;
	}
	return &c->gs[g];
}

static void group_free(Group *G) {
	free(G->x); free(G->y); free(G->f); free(G->tx); free(G->ty); free(G->tf); free(G->fresh); free(G->wk); free(G->vpx); free(G->vpy); free(G->ix); free(G->iy); free(G->pwx); free(G->pwy); free(G->hit); free(G->sq); free(G->vx); free(G->vy); free(G->ox); free(G->oy);
	free(G->pfx); free(G->pfy); free(G->pr); free(G->cd); free(G->fs); free(G->fd); free(G->fd1); free(G->fpass); free(G->ln); free(G->lr); free(G->lm);
	free(G->lx); free(G->ly); free(G->lf); free(G->wx); free(G->wy); free(G->wf);
	free(G->fbh); free(G->fbs); free(G->frk); free(G->ffm); free(G->drop); free(G->tfoe);
	memset(G, 0, sizeof(Group));
}

static void group_size(Group *G, int n) {
	if (n > G->cap) {
		int c = G->cap ? G->cap : 16;
		while (c < n) c *= 2;
		G->x = realloc(G->x, c * sizeof(float)); G->y = realloc(G->y, c * sizeof(float));
		G->f = realloc(G->f, c * sizeof(float)); G->tx = realloc(G->tx, c * sizeof(float));
		G->ty = realloc(G->ty, c * sizeof(float)); G->tf = realloc(G->tf, c * sizeof(float));
		G->fresh = realloc(G->fresh, c);
		G->fpass = realloc(G->fpass, c);
		G->wk = realloc(G->wk, c); G->vpx = realloc(G->vpx, c * sizeof(float)); G->vpy = realloc(G->vpy, c * sizeof(float)); G->ix = realloc(G->ix, c * sizeof(float)); G->iy = realloc(G->iy, c * sizeof(float)); G->pwx = realloc(G->pwx, c * sizeof(float)); G->pwy = realloc(G->pwy, c * sizeof(float));
		G->hit = realloc(G->hit, (size_t)c * 3);
		G->sq = realloc(G->sq, c * sizeof(float));
		G->vx = realloc(G->vx, c * sizeof(float)); G->vy = realloc(G->vy, c * sizeof(float));
		G->ox = realloc(G->ox, c * sizeof(float)); G->oy = realloc(G->oy, c * sizeof(float));
		G->pfx = realloc(G->pfx, c * sizeof(float)); G->pfy = realloc(G->pfy, c * sizeof(float)); G->pr = realloc(G->pr, c * sizeof(float)); G->cd = realloc(G->cd, c * sizeof(float)); G->fs = realloc(G->fs, c * sizeof(float));
		G->cap = c;
	}
	for (int i = G->n; i < n; i++) { G->x[i] = G->ax; G->y[i] = G->ay; G->f[i] = G->aa; G->tx[i] = G->ax; G->ty[i] = G->ay; G->tf[i] = G->aa; G->pwx[i] = G->ax; G->pwy[i] = G->ay; /* (found 12 Dec 2026: left unset, read before his first target, and the same battle came out differently) */ G->fresh[i] = 1; G->wk[i] = 0; G->vpx[i] = G->vpy[i] = G->ix[i] = G->iy[i] = 0.0f; G->hit[i * 3] = G->hit[i * 3 + 1] = G->hit[i * 3 + 2] = 0; G->fpass[i] = 0; G->sq[i] = 0.0f; G->vx[i] = G->vy[i] = 0.0f; G->ox[i] = G->ax; G->oy[i] = G->ay; G->pfx[i] = G->pfy[i] = G->pr[i] = G->cd[i] = G->fs[i] = 0.0f; }
	G->n = n;   /* a group that loses men loses its last ones: the ranks behind step up */
}

static float hash01(int i, int salt) {
	uint32_t h = (uint32_t)i * 2654435761u ^ (uint32_t)(salt + 7) * 40503u;
	h ^= h >> 15; h *= 2246822519u; h ^= h >> 13;
	return (float)(h & 0xFFFFFF) / 16777216.0f;
}

static float wrap_pi(float a) {
	while (a > PI_F) a -= 2 * PI_F;
	while (a < -PI_F) a += 2 * PI_F;
	return a;
}

/* closest points between two segments p1-q1 and p2-q2 */
static void seg_closest(float p1x, float p1y, float q1x, float q1y, float p2x, float p2y, float q2x, float q2y,
		float *c1x, float *c1y, float *c2x, float *c2y) {
	float d1x = q1x - p1x, d1y = q1y - p1y, d2x = q2x - p2x, d2y = q2y - p2y;
	float rx = p1x - p2x, ry = p1y - p2y;
	float a = d1x * d1x + d1y * d1y, e = d2x * d2x + d2y * d2y, f = d2x * rx + d2y * ry;
	float s, t;
	if (a <= 1e-8f && e <= 1e-8f) { s = t = 0; }
	else if (a <= 1e-8f) { s = 0; t = f / e; t = t < 0 ? 0 : (t > 1 ? 1 : t); }
	else {
		float cc = d1x * rx + d1y * ry;
		if (e <= 1e-8f) { t = 0; s = -cc / a; s = s < 0 ? 0 : (s > 1 ? 1 : s); }
		else {
			float b = d1x * d2x + d1y * d2y, den = a * e - b * b;
			s = den != 0 ? (b * f - cc * e) / den : 0;
			s = s < 0 ? 0 : (s > 1 ? 1 : s);
			t = (b * s + f) / e;
			if (t < 0) { t = 0; s = -cc / a; s = s < 0 ? 0 : (s > 1 ? 1 : s); }
			else if (t > 1) { t = 1; s = (b - cc) / a; s = s < 0 ? 0 : (s > 1 ? 1 : s); }
		}
	}
	*c1x = p1x + d1x * s; *c1y = p1y + d1y * s;
	*c2x = p2x + d2x * t; *c2y = p2y + d2y * t;
}

/* ------------------------------------------------------------------ the spatial hash */
static uint32_t cell_hash(int cx, int cy, int mask) {
	return ((uint32_t)cx * 73856093u ^ (uint32_t)cy * 19349663u) & (uint32_t)mask;
}

static void build_hash(Crowd *c) {
	int need = 1024;
	while (need < c->total) need *= 2;   /* (a few men share each cell, so as many slots as men leave few clashes; more only costs clearing them) */
	if (need != c->hcap) {
		c->cell_start = realloc(c->cell_start, (need + 1) * sizeof(int));
		c->hcap = need;
	}
	c->cell_items = realloc(c->cell_items, (c->total + 1) * sizeof(int));
	static int *fill = NULL; static int fill_cap = 0;
	if (fill_cap < c->hcap) { fill = realloc(fill, c->hcap * sizeof(int)); fill_cap = c->hcap; }
	static uint32_t *hk = NULL; static int hk_cap = 0;
	if (hk_cap < c->total + 1) { hk = realloc(hk, (c->total + 1) * sizeof(uint32_t)); hk_cap = c->total + 1; }
	int mask = c->hcap - 1;
	memset(c->cell_start, 0, (c->hcap + 1) * sizeof(int));
	float inv = 1.0f / c->cell;
	for (int k = 0; k < c->total; k++) {
		c->CX[k] = (int)floorf(c->X[k] * inv); c->CY[k] = (int)floorf(c->Y[k] * inv);
		hk[k] = cell_hash(c->CX[k], c->CY[k], mask);
		c->cell_start[hk[k] + 1]++;
	}
	for (int h = 0; h < c->hcap; h++) c->cell_start[h + 1] += c->cell_start[h];
	memcpy(fill, c->cell_start, c->hcap * sizeof(int));
	for (int k = 0; k < c->total; k++) c->cell_items[fill[hk[k]]++] = k;
}

#define COPY_CHUNK 2048   /* (men per helper's share when copying the flat lists) */
static void gather_task(void *p, int t) {
	Crowd *c = (Crowd *)p;
	int k1 = (t + 1) * COPY_CHUNK; if (k1 > c->total) k1 = c->total;
	for (int k = t * COPY_CHUNK; k < k1; k++) {
		Group *G = &c->gs[c->mg[k]]; int i = c->mi[k];
		c->X[k] = G->x[i]; c->Y[k] = G->y[i];
		if (G->half > 0.0f) { c->HX[k] = cosf(G->f[i]) * G->half; c->HY[k] = sinf(G->f[i]) * G->half; } else c->HX[k] = c->HY[k] = 0.0f;
		c->RA[k] = G->rad; c->W[k] = P_MASS[G->kind < 0 || G->kind > 2 ? 0 : G->kind]; c->S[k] = (int8_t)G->side;
		c->VX[k] = G->vx[i]; c->VY[k] = G->vy[i];
	}
}
static void gather(Crowd *c) { par_for((c->total + COPY_CHUNK - 1) / COPY_CHUNK, gather_task, c); }

static void scatter(Crowd *c) {
	for (int k = 0; k < c->total; k++) {
		Group *G = &c->gs[c->mg[k]]; int i = c->mi[k]; G->x[i] = c->X[k]; G->y[i] = c->Y[k];
		float q = c->QA[k] - sqrtf(c->QX[k] * c->QX[k] + c->QY[k] * c->QY[k]);
		G->sq[i] = q > 0.0f ? q : 0.0f;
	}
}

/* the nearest man of group tgt (or of any enemy group if tgt < 0) to (px, py), within reach:
 * his place in the flat list + 1, or 0 if none */
static int foe_ok(const Group *G, int gid) {
	for (int j = 0; j < G->nok; j++) if (G->ok[j] == gid) return 1;
	return 0;
}

/* as nearest_foe, but only men of the groups G may step up to */
/* a rider goes only for an enemy man on the outside of his ranks: one with a comrade within a pace
 * between him and the rider is covered (your words, 12 Dec 2026: the cavalry strike the first row from
 * behind, they don't run through formations; found: riders went on between the files for men inside) */
static int backed(const Crowd *c, int k, float ux, float uy);
static int covered(const Crowd *c, int k, float px, float py) { return backed(c, k, px - c->X[k], py - c->Y[k]); }
static int nearest_foe_ok(Crowd *c, const Group *G, float px, float py, float reach, float *qx, float *qy) {
	if (G->nok == 0) return 0;
	float inv = 1.0f / c->cell;
	int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv), mask = c->hcap - 1;
	int rings = (int)ceilf(reach * inv);
	float best = reach * reach; int found = 0;
	for (int r = 0; r <= rings; r++) {
		float ring_d = (r - 1) * c->cell;
		if (found && ring_d > 0 && ring_d * ring_d > best) break;
		for (int dy = -r; dy <= r; dy++) for (int dx = -r; dx <= r; dx++) {
			if (dx != -r && dx != r && dy != -r && dy != r) continue;
			uint32_t h = cell_hash(cx + dx, cy + dy, mask);
			for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
				int k = c->cell_items[q];
				if (c->S[k] == G->side || !foe_ok(G, c->mg[k])) continue;
				float ddx = c->X[k] - px, ddy = c->Y[k] - py, d2 = ddx * ddx + ddy * ddy;
				if (d2 < best && !(G->kind == 2 && covered(c, k, px, py))) { best = d2; *qx = c->X[k]; *qy = c->Y[k]; found = k + 1; }
			}
		}
	}
	return found;
}

static int nearest_foe(Crowd *c, int side, int tgt, float px, float py, float reach, float *qx, float *qy) {
	float inv = 1.0f / c->cell;
	int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv), mask = c->hcap - 1;
	int rings = (int)ceilf(reach * inv);
	float best = reach * reach; int found = 0;
	for (int r = 0; r <= rings; r++) {
		float ring_d = (r - 1) * c->cell;
		if (found && ring_d > 0 && ring_d * ring_d > best) break;
		for (int dy = -r; dy <= r; dy++) for (int dx = -r; dx <= r; dx++) {
			if (dx != -r && dx != r && dy != -r && dy != r) continue;
			uint32_t h = cell_hash(cx + dx, cy + dy, mask);
			for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
				int k = c->cell_items[q];
				if (c->S[k] == side || (tgt >= 0 && c->mg[k] != tgt)) continue;
				float ddx = c->X[k] - px, ddy = c->Y[k] - py, d2 = ddx * ddx + ddy * ddy;
				if (d2 < best) { best = d2; *qx = c->X[k]; *qy = c->Y[k]; found = k + 1; }
			}
		}
	}
	return found;
}

/* riders in a fight ride in on an enemy man up to this far from them (estimate; as far as a
 * rider can see who is free to strike over the heads of his own men) */
#define RIDE_IN_REACH 40.0f
#define RIDE_TAKEN 1.5f    /* a friend this near an enemy man (middles: a horse touching him head on is 1.25 m) already stands on him */
#define RIDE_KEEP_FACE 0.5f   /* cos 60 degrees */
#define RIDE_TIE 0.02f   /* (two riders as near as each other to an enemy man, within this: both his) */
#define RIDE_BEHIND 3.0f   /* one of his own closer than this before him: he waits behind him */
#define RIDE_INSIDE_R 1.6f /* a man with this many of his own within this reach stands inside their ranks: */
#define RIDE_INSIDE_N 7    /* in ranks a pace apart he has 8, on an edge 5, at a corner 3 */

/* is (px, py) within reach of the ground any enemy group stands on? (a cheap test first: the
 * search for the nearest enemy man looks at every cell within reach) */
static int near_enemy_box(Crowd *c, int side, float px, float py, float reach) {
	for (int h = 0; h < c->ng; h++) {
		Group *H = &c->gs[h];
		if (!H->used || H->n == 0 || H->side == side) continue;
		if (px > H->bx0 - reach && px < H->bx1 + reach && py > H->by0 - reach && py < H->by1 + reach) return 1;
	}
	return 0;
}


/* the nearest point of the ground an enemy group stands on, within reach of (px, py): riders in
 * a fight further than RIDE_IN_REACH from every enemy man ride for it, round their own men, to
 * find one free to strike (3.4a: "those who can't reach flow on round the sides") */
#define RIDE_FAR 150.0f
static int nearest_enemy_ground(Crowd *c, int side, int tgt, float px, float py, float reach, float *qx, float *qy) {
	float best = reach * reach; int found = 0;
	for (int h = 0; h < c->ng; h++) {
		Group *H = &c->gs[h];
		if (!H->used || H->n == 0 || H->side == side || (tgt >= 0 && h != tgt)) continue;
		float x = px < H->bx0 ? H->bx0 : (px > H->bx1 ? H->bx1 : px);
		float y = py < H->by0 ? H->by0 : (py > H->by1 ? H->by1 : py);
		float d2 = (x - px) * (x - px) + (y - py) * (y - py);
		if (d2 < best) { best = d2; *qx = x; *qy = y; found = 1; }
	}
	return found;
}
/* is a man of his own side (not himself, g/i) standing within r of (px, py), and nearer the
 * enemy man at (fx, fy) than he is by more than ahead? (one before him, in his way) */
static int friend_near(Crowd *c, int side, int g, int i, float px, float py, float r, float fx, float fy, float my_d, float ahead) {
	float inv = 1.0f / c->cell;
	int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv), mask = c->hcap - 1;
	for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
		uint32_t h = cell_hash(cx + dx, cy + dy, mask);
		for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
			int k = c->cell_items[q];
			if (c->S[k] != side || (c->mg[k] == g && c->mi[k] == i)) continue;
			float ddx = c->X[k] - px, ddy = c->Y[k] - py;
			if (ddx * ddx + ddy * ddy < r * r) {
				float ex = c->X[k] - fx, ey = c->Y[k] - fy;
				if (sqrtf(ex * ex + ey * ey) < my_d - ahead) return 1;
			}
		}
	}
	return 0;
}


/* How near the nearest enemy stands to each man (within RIDE_TAKEN, middles), and which stand
 * inside their own ranks, from where all stood at the start of the step; each man's mark written by his own helper. Only needed while
 * riders fight (their flowing round to a free enemy, 3.4a). */
static void taken_task(void *p, int t) {
	Crowd *c = (Crowd *)p;
	int k1 = (t + 1) * COPY_CHUNK; if (k1 > c->total) k1 = c->total;
	float inv = 1.0f / c->cell; int mask = c->hcap - 1;
	for (int k = t * COPY_CHUNK; k < k1; k++) {
		float px = c->X[k], py = c->Y[k]; int side = c->S[k], own = 0; float near2 = RIDE_TAKEN * RIDE_TAKEN;
		int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv);
		for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
			uint32_t h = cell_hash(cx + dx, cy + dy, mask);
			for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
				int j = c->cell_items[q];
				float ex = c->X[j] - px, ey = c->Y[j] - py, e2 = ex * ex + ey * ey;
				if (c->S[j] != side) { if (e2 < near2) near2 = e2; }
				else if (j != k && e2 < RIDE_INSIDE_R * RIDE_INSIDE_R) own++;
			}
		}
		/* 2: inside his own ranks, out of reach; and how near the nearest enemy is */
		c->TK[k] = (uint8_t)(own >= RIDE_INSIDE_N ? 2 : 0);
		c->TKD[k] = near2 < RIDE_TAKEN * RIDE_TAKEN ? sqrtf(near2) : 1e9f;
	}
}
static void build_free(Crowd *c);
static void mark_taken(Crowd *c) {
	int any = 0;
	for (int g = 0; g < c->ng; g++) if (c->gs[g].used && c->gs[g].kind == 2 && c->gs[g].press != 0.0f) any = 1;
	if (c->total <= 0) return;
	if (any) par_for((c->total + COPY_CHUNK - 1) / COPY_CHUNK, taken_task, c);
	else { memset(c->TK, 0, (size_t)c->total); for (int k = 0; k < c->total; k++) c->TKD[k] = 1e9f; }   /* (no rider pressing: nobody taken) */
	build_free(c);   /* (every step: the back rank looks for an enemy at its back by it too; found 12 Dec 2026, left from an old step it named men no longer there, and the same battle came out differently) */
}
/* The men a rider can reach (TK 0: on the outside of their ranks), in a grid of
 * their own with cells FREE_CELL wide, so a rider looking for one within RIDE_IN_REACH looks at a
 * few big cells, not every small one (for speed: the same men are found). Built once a step,
 * in the order of the flat list. */
#define FREE_CELL 8.0f
static int *free_start = NULL, *free_items = NULL; static int free_cap = 0, free_n = 0, free_hcap = 0;
static void build_free(Crowd *c) {
	free_n = 0;
	for (int k = 0; k < c->total; k++) if (!c->TK[k]) free_n++;
	int need = 256; while (need < free_n) need *= 2;
	if (need != free_hcap) { free_start = realloc(free_start, (need + 1) * sizeof(int)); free_hcap = need; }
	if (free_cap < free_n + 1) { free_cap = free_n + 1; free_items = realloc(free_items, free_cap * sizeof(int)); }
	static int *fill = NULL; static int fill_cap = 0;
	if (fill_cap < free_hcap) { fill = realloc(fill, free_hcap * sizeof(int)); fill_cap = free_hcap; }
	int mask = free_hcap - 1; float inv = 1.0f / FREE_CELL;
	memset(free_start, 0, (free_hcap + 1) * sizeof(int));
	for (int k = 0; k < c->total; k++) if (!c->TK[k]) free_start[cell_hash((int)floorf(c->X[k] * inv), (int)floorf(c->Y[k] * inv), mask) + 1]++;
	for (int h = 0; h < free_hcap; h++) free_start[h + 1] += free_start[h];
	memcpy(fill, free_start, free_hcap * sizeof(int));
	for (int k = 0; k < c->total; k++) if (!c->TK[k]) free_items[fill[cell_hash((int)floorf(c->X[k] * inv), (int)floorf(c->Y[k] * inv), mask)]++] = k;
}

/* the enemy men within r of (px, py), at most max of them (the hash's own order: the same each
 * time); their indices into nb, how many back */
#define RIDE_NEAR_R 2.2f
#define RIDE_NEAR_MAX 24
static int enemies_near(Crowd *c, int side, float px, float py, float r, int *nb, int max) {
	float inv = 1.0f / c->cell; int mask = c->hcap - 1, n = 0;
	int x0 = (int)floorf((px - r) * inv), x1 = (int)floorf((px + r) * inv), y0 = (int)floorf((py - r) * inv), y1 = (int)floorf((py + r) * inv);
	for (int cy = y0; cy <= y1; cy++) for (int cx = x0; cx <= x1; cx++) {
		uint32_t h = cell_hash(cx, cy, mask);
		for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
			int k = c->cell_items[q];
			if (c->S[k] == side || c->CX[k] != cx || c->CY[k] != cy) continue;
			float ex = c->X[k] - px, ey = c->Y[k] - py;
			if (ex * ex + ey * ey < r * r && n < max) nb[n++] = k;
		}
	}
	return n;
}

/* the nearest enemy man within reach of (px, py) free to strike: nobody stands within RIDE_TAKEN
 * of him, or he (at px, py) is the nearest who does, so each enemy man is the one rider's nearest
 * him and the others look further (riders flow round to an enemy free to strike, 3.4a; play,
 * 9 Dec: counting a man taken by whoever was near, riders side by side left each other gaps).
 * If none within reach is free, the nearest (the body rules keep him behind whoever is there).
 * Returns his index + 1, or 0. */
static int nearest_free_foe(Crowd *c, const Group *G, float px, float py, float reach, float *qx, float *qy) {
	int side = G->side;
	if (G->nok == 0) return 0;
	float inv = 1.0f / FREE_CELL;
	int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv), mask = free_hcap - 1;
	int rings = (int)ceilf(reach * inv);
	float best = reach * reach; int found = 0;
	for (int r = 0; r <= rings; r++) {
		float ring_d = (r - 1) * FREE_CELL;
		if (found && ring_d > 0 && ring_d * ring_d > best) break;
		for (int dy = -r; dy <= r; dy++) for (int dx = -r; dx <= r; dx++) {
			if (dx != -r && dx != r && dy != -r && dy != r) continue;
			uint32_t h = cell_hash(cx + dx, cy + dy, mask);
			for (int q = free_start[h]; q < free_start[h + 1]; q++) {
				int k = free_items[q];
				if (c->S[k] == side || !foe_ok(G, c->mg[k])) continue;
				float ddx = c->X[k] - px, ddy = c->Y[k] - py, d2 = ddx * ddx + ddy * ddy;
				if (d2 < best && !(G->kind == 2 && covered(c, k, px, py)) && (c->TKD[k] > RIDE_TAKEN || d2 <= (c->TKD[k] + RIDE_TIE) * (c->TKD[k] + RIDE_TIE))) { best = d2; *qx = c->X[k]; *qy = c->Y[k]; found = k + 1; }
			}
		}
	}
	if (found) return found;
	return nearest_foe_ok(c, G, px, py, reach, qx, qy);
}

/* is a man of his own side standing just before (px, py), the way (hx, hy) faces: along it
 * more than a few cm and less than ahead, and less than a man's width to either side? */
#define P_MAXC 8   /* (bodies a man is counted touching, for pressure: 3.4d) */
static int flee_way(Group *G, float px, float py, float *wx, float *wy);
static int flee_way_on(Group *G, const float *map, float px, float py, float *wx, float *wy);
static float p_slow(int kind, float p);
static float p_crush(int kind, float p);
/* the least room friends keep between their bodies unless something presses them together (3.4d) */
#define FRIEND_GAP 0.06f
/* what a man wants (3.4e: rules only set wants; his legs and the bodies he touches move him) */
#define W_PLACE 0   /* a place: he steps to it and stops on it, moving on with it as it moves */
#define W_WAY 1     /* a way to go: he goes that way at his pace (tx: where that takes him this step) */

static int friend_ahead(Crowd *c, int side, int g, int i, float px, float py, float hx, float hy, float ahead) {
	float inv = 1.0f / c->cell;
	int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv), mask = c->hcap - 1;
	int rings = (int)ceilf(ahead * inv);
	for (int dy = -rings; dy <= rings; dy++) for (int dx = -rings; dx <= rings; dx++) {
		uint32_t h = cell_hash(cx + dx, cy + dy, mask);
		for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
			int k = c->cell_items[q];
			if (c->S[k] != side || (c->mg[k] == g && c->mi[k] == i)) continue;
			float ex = c->X[k] - px, ey = c->Y[k] - py;
			float along = ex * hx + ey * hy, across = -ex * hy + ey * hx;
			if (along > 0.3f && along < ahead && fabsf(across) < 0.75f) return 1;
		}
	}
	return 0;
}

/* the nearest enemy man straight before (px, py) in his own lane: along the way (hx, hy) faces,
 * within reach, less than lane to either side (and only if further than near: else there is
 * no open ground before him), of a group not running
 * (the chase is the group's, 10). How far along, or -1. */
static float foe_in_lane(Crowd *c, int side, float px, float py, float hx, float hy, float near, float reach, float lane) {
	float inv = 1.0f / c->cell; int mask = c->hcap - 1;
	float best = -1.0f;
	int lastx = 1 << 30, lasty = 1 << 30;
	for (float t = 0.0f; t <= reach + c->cell; t += c->cell * 0.5f) {
		if (best >= 0.0f && t > best + c->cell * 2.0f) break;
		float sx = px + hx * t, sy = py + hy * t;
		int cx = (int)floorf(sx * inv), cy = (int)floorf(sy * inv);
		if (cx == lastx && cy == lasty) continue;
		lastx = cx; lasty = cy;
		for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
			uint32_t h = cell_hash(cx + dx, cy + dy, mask);
			for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
				int k = c->cell_items[q];
				if (c->S[k] == side || c->gs[c->mg[k]].mode == M_FLEE) continue;
				float ex = c->X[k] - px, ey = c->Y[k] - py;
				float along = ex * hx + ey * hy, across = -ex * hy + ey * hx;
				if (along <= 0.0f || along > reach || fabsf(across) >= lane) continue;
				if (best < 0.0f || along < best) best = along;
			}
		}
	}
	return best > near ? best : -1.0f;   /* an enemy already within near: no open ground before him */
}


/* Engaged foot (Game Design 3.4b): a man with nobody of his own just before him and an enemy
 * man straight before him in his lane, further off than near, walks straight on toward him at
 * the pace (his group's speed), facing the group's front: men press into a gap in their files,
 * they don't slide round to the nearest enemy. Returns 1 if he does (tx, ty, tf set), else 0. */
#define FLOW_REACH 50.0f   /* how far before him a man sees open ground and an enemy (estimate) */
#define FLOW_MIN 3.5f      /* a group in its ranks: beyond the reach of a man stepping up from his place */
#define FLOW_FILE 2.2f     /* one of his own closer than this before him: he stays behind him */
#define FLOW_LANE 1.0f     /* his lane: a man's width to either side */
#define FLOW_OUT 3.0f      /* a man this far from his place is out of the ranks */
static int flow_man(Crowd *c, Group *G, int g, int i, float ox, float oy, float hx, float hy, float near, float *tx, float *ty, float *tf) {
	float px = G->x[i], py = G->y[i];
	if (friend_ahead(c, G->side, g, i, px, py, hx, hy, FLOW_FILE)) return 0;
	float along = foe_in_lane(c, G->side, ox, oy, hx, hy, near, FLOW_REACH, FLOW_LANE);
	if (along < 0.0f) return 0;
	/* up to where his body would meet the enemy's, no further: he walks up to him, he doesn't
	 * shove through (the step-up then fights him body to body) */
	float stop = along - (G->rad + G->half) * 2.0f;
	if (stop < 0.0f) stop = 0.0f;
	*tx = px + hx * stop; *ty = py + hy * stop; *tf = atan2f(hy, hx);
	/* the group is out of its ranks once a man has walked well clear of his place (a step or two
	 * to meet a ragged line is not) */
	if ((px - ox) * (px - ox) + (py - oy) * (py - oy) > FLOW_OUT * FLOW_OUT) InterlockedIncrement((volatile LONG *)&G->flowing);
	return 1;
}

/* ------------------------------------------------------------------ one step */
static int edge_of(float face, float dx, float dy) {
	float a = fabsf(wrap_pi(atan2f(dy, dx) - face));
	/* the pentagon's two front edges face 58 degrees off the point: up to 74 is front,
	 * from 135 the straight back edge (Game Design 3.4a) */
	return a < 1.2915f ? E_FRONT : (a < 2.3562f ? E_SIDE : E_REAR);
}

static void note_touch(Crowd *c, int k, int foe_g, int edge_struck) {
	/* man k touches a man of foe_g; edge_struck: the edge of that man his front strikes, or -1 */
	for (int s = 0; s < 2; s++) {
		int at = k * 2 + s;
		if (c->slot_g[at] == foe_g) {
			if (edge_struck > c->slot_e[at]) c->slot_e[at] = (int8_t)edge_struck;
			return;
		}
		if (c->slot_g[at] < 0) { c->slot_g[at] = foe_g; c->slot_e[at] = (int8_t)edge_struck; return; }
	}
}

static Rec *rec_of(Crowd *c, int g, int foe) {
	for (int r = 0; r < c->nrec; r++) if (c->recs[r].g == g && c->recs[r].foe == foe) return &c->recs[r];
	c->recs = grow(c->recs, &c->caprec, c->nrec + 1, sizeof(Rec));
	Rec *R = &c->recs[c->nrec++];
	memset(R, 0, sizeof(Rec)); R->g = g; R->foe = foe;
	return R;
}

typedef struct { Crowd *c; float dt; int ntask, cap; int *tg, *ti; } TargetJob;
#define TARGET_CHUNK 192
static void targets_task(void *p, int t) {
	TargetJob *J = (TargetJob *)p;
	Crowd *c = J->c; float dt = J->dt;
	int g = J->tg[t];
	Group *G = &c->gs[g];
	float rot = G->aa + PI_F * 0.5f, co = cosf(rot), si = sinf(rot);
	int loose = G->loose && G->kind == 0;
	float gx = cosf(G->aa), gy = sinf(G->aa);   /* the group's front */
	/* how fast the group's places move: its anchor's way and its turning (3.4e: a man moves on with his place) */
	float gvx = 0.0f, gvy = 0.0f, gom = 0.0f;
	if (G->pset && dt > 0.0f) { gvx = (G->ax - G->pax) / dt; gvy = (G->ay - G->pay) / dt; gom = wrap_pi(G->aa - G->paa) / dt; }
	float vtop = G->speed + G->catchup;
	int i1 = J->ti[t] + TARGET_CHUNK; if (i1 > G->n) i1 = G->n;
	{
		for (int i = J->ti[t]; i < i1; i++) {
			float tx, ty, tf, vpx = 0.0f, vpy = 0.0f; uint8_t wk = W_PLACE;
			if (G->fresh[i]) {
				/* a new man (or his group put down somewhere new): straight at his place */
				if (G->mode == M_WORLD && i < G->nw) { G->x[i] = G->wx[i]; G->y[i] = G->wy[i]; G->f[i] = G->wf[i]; }
				else if (i < G->nl) {
					G->x[i] = G->ax + G->lx[i] * co - G->ly[i] * si; G->y[i] = G->ay + G->lx[i] * si + G->ly[i] * co;
					G->f[i] = G->aa + G->lf[i];
				} else { G->x[i] = G->ax; G->y[i] = G->ay; G->f[i] = G->aa; }
				G->fresh[i] = 0;
				G->ox[i] = G->x[i]; G->oy[i] = G->y[i]; G->vx[i] = G->vy[i] = 0.0f;
			}
			if (G->mode == M_WORLD && i < G->nw) {
				tx = G->wx[i]; ty = G->wy[i]; tf = G->wf[i];
				if (i < G->pwset && dt > 0.0f) {   /* (how fast his place on the ground moves: 3.4e) */
					vpx = (tx - G->pwx[i]) / dt; vpy = (ty - G->pwy[i]) / dt;
					float l = sqrtf(vpx * vpx + vpy * vpy); if (l > vtop) { vpx *= vtop / l; vpy *= vtop / l; }
				}
				if (dt > 0.0f) { G->pwx[i] = tx; G->pwy[i] = ty; }
				if (G->stepup && G->kind == 2) {
					/* riders of a column that ended at the enemy, going to their places in its line on the ground: one with an
					 * enemy man a few paces before his place rides up to him, body to body, as any rider in a line does (3.4c
					 * wish 4; 6.5: "riding up to the enemy the moment they are near"). Found 17 Dec 2026: held to their places
					 * 2 m off his back while the rest came on, 1 to 5 of 156 touched him, and his danger bar never saw them */
					float qx, qy, hx = cosf(tf), hy = sinf(tf);
					int kf = nearest_foe_ok(c, G, tx, ty, 6.0f, &qx, &qy);
					if (kf) {
						float dx = qx - tx, dy = qy - ty, d = sqrtf(dx * dx + dy * dy);
						if (d > 1e-4f && (dx * hx + dy * hy) > 0.34f * d) {   /* within 70 degrees of his front */
							int kk = kf - 1;
							float rr = G->rad + c->RA[kk];
							float lo = 0.0f, hi = 1.0f, ex = G->half * hx, ey = G->half * hy;
							for (int it = 0; it < 10; it++) {
								float m = (lo + hi) * 0.5f, px = tx + dx * m, py = ty + dy * m;
								float p1x, p1y, p2x, p2y;
								seg_closest(px - ex, py - ey, px + ex, py + ey, qx - c->HX[kk], qy - c->HY[kk], qx + c->HX[kk], qy + c->HY[kk], &p1x, &p1y, &p2x, &p2y);
								float sx = p2x - p1x, sy = p2y - p1y;
								if (sx * sx + sy * sy > rr * rr) lo = m; else hi = m;
							}
							float sx = tx + dx * lo, sy = ty + dy * lo;
							if (!friend_near(c, G->side, (int)(G - c->gs), i, sx, sy, G->rad * 1.8f, qx, qy, sqrtf((qx - G->x[i]) * (qx - G->x[i]) + (qy - G->y[i]) * (qy - G->y[i])), G->half * 2.0f)) {
								tx = sx; ty = sy; vpx = vpy = 0.0f;
							}
						}
					}
				}
			}
			else if (G->mode == M_HOLD || (G->mode != M_WORLD && G->mode != M_FLEE && i >= G->nl)) { tx = G->x[i]; ty = G->y[i]; tf = G->f[i]; }
			else if (G->mode == M_FLEE) {
				/* away toward his own side, and clear of every enemy man near him; with a place to
				 * gather at, by the way-out map: through the nearest gap for him, then straight there (8.6) */
				float spread = 0.0f;   /* (they run close together, not scattered: your words, 12 Dec 2026) */
				float cs = cosf(spread), sn = sinf(spread), px = G->x[i], py = G->y[i], ux = G->dirx, uy = G->diry, keep = 2.5f;
				if (G->goal && G->fd) {
					float wx, wy;
					int inside = px >= G->fx0 && py >= G->fy0 && px < G->fx0 + G->fw * G->fcs && py < G->fy0 + G->fh * G->fcs;
					if (!G->fpass[i] && (px - G->gpx) * (px - G->gpx) + (py - G->gpy) * (py - G->gpy) < (GAP_R + 1.0f) * (GAP_R + 1.0f)) G->fpass[i] = 1;   /* (through the gap) */
					if (flee_way_on(G, G->fpass[i] ? G->fd1 : G->fd, px, py, &wx, &wy) && (wx != 0.0f || wy != 0.0f)) { ux = wx; uy = wy; }
					if (inside) { cs = 1.0f; sn = 0.0f; keep = 0.8f; }   /* (in the press, no scattering: the gap is where it is) */
				}
				float vx = ux * cs - uy * sn, vy = ux * sn + uy * cs;
				float inv = 1.0f / c->cell; int mask = c->hcap - 1;
				int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv);
				float ax = 0, ay = 0;
				for (int dy = -2; dy <= 2; dy++) for (int dx = -2; dx <= 2; dx++) {
					uint32_t h = cell_hash(cx + dx, cy + dy, mask);
					for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
						int k = c->cell_items[q];
						float ddx = px - c->X[k], ddy = py - c->Y[k], d2 = ddx * ddx + ddy * ddy;
						if (c->S[k] == G->side) continue;   /* (friends: the body rules keep him clear of them, 3.4c) */
						if (d2 > 0.0001f && d2 < 36.0f) { ax += ddx / d2; ay += ddy / d2; }
					}
				}
				vx += ax * keep; vy += ay * keep;
				float l = sqrtf(vx * vx + vy * vy);
				if (l > 1e-5f) { vx /= l; vy /= l; }
				float pace = G->speed * (0.85f + 0.3f * hash01(i * 3 + 1, G->side));
				tx = px + vx * pace * dt; ty = py + vy * pace * dt;
				tf = atan2f(vy, vx);
				wk = W_WAY;
			} else {
				float lx = G->lx[i], ly = G->ly[i];
				tx = G->ax + lx * co - ly * si; ty = G->ay + lx * si + ly * co;
				tf = G->aa + G->lf[i];
				vpx = gvx - gom * (ty - G->ay); vpy = gvy + gom * (tx - G->ax);
				{ float l = sqrtf(vpx * vpx + vpy * vpy); if (l > vtop) { vpx *= vtop / l; vpy *= vtop / l; } }   /* (a group put down somewhere new: its places jump) */
				if (loose) {
					/* out of the ranks: where he is (3.4b), giving ground with his group when it is
					 * pushed (dir: the push, m/s, on the field) */
					tx = G->x[i] + G->dirx * dt; ty = G->y[i] + G->diry * dt; tf = G->f[i];
					wk = W_WAY; vpx = vpy = 0.0f;
				}
				if (G->press == 0.0f && (loose || (G->flow && G->kind == 0))) {
					/* the fight pausing, or the enemy stepped away: he presses on only into open
					 * ground; in the ranks only toward an enemy well before his place (3.4b) */
					if (G->flow && flow_man(c, G, g, i, loose ? G->x[i] : tx, loose ? G->y[i] : ty, loose ? gx : cosf(tf), loose ? gy : sinf(tf), loose ? 0.0f : FLOW_MIN, &tx, &ty, &tf)) { wk = W_PLACE; vpx = vpy = 0.0f; }
				} else if (G->press != 0.0f || G->stepup) {
					/* In the fight, or (stepup) not, but with an enemy a few paces before him (3.4c wish 4). A man with an enemy within a few paces before him steps up to
					 * him, body to body, and presses on him to his own rhythm; the rest lean in
					 * behind them the way they face. */
					float ph = (float)i * 2.3999632f, beat = 0.75f + 0.25f * sinf(c->time * 1.9f + ph);
					float qx, qy, hx = cosf(tf), hy = sinf(tf);
					if (loose) { hx = gx; hy = gy; }   /* (a loose man looks for him before the group's front) */
					int up = 0;
					int edge_man = loose || G->kind == 2 || (i < G->files && G->quarter != 1 && G->quarter != -1) || (i >= G->n - G->files && i < G->nl && fabsf(G->lf[i]) > 1.5708f) || (G->files < 0 && i < G->nfill && G->ffm[i]);   /* riders have no ranks (3.4a): any who can, rides up */
					/* turned on their spots to an enemy at its end (16 Dec 2026): the end file he faces is its front rank now, the old front rank its side */
					if (!edge_man && G->files > 0 && i < G->nl && ((G->quarter == -1 && i % G->files == 0) || (G->quarter == 1 && (i % G->files == G->files - 1 || i == G->n - 1)))) edge_man = 1;
					if (loose && friend_ahead(c, G->side, g, i, G->x[i], G->y[i], gx, gy, FLOW_FILE)) edge_man = 0;   /* one of his own before him */
					int kf = 0;
					if (edge_man) kf = nearest_foe_ok(c, G, tx, ty, G->kind == 2 ? 6.0f : 3.5f, &qx, &qy);   /* riders too: first one just before his place, as foot (3.4a) */
					if (kf) {
						float dx = qx - tx, dy = qy - ty, d = sqrtf(dx * dx + dy * dy);
						if (d > 1e-4f && (dx * hx + dy * hy) > 0.34f * d) {   /* within 70 degrees of his front */
							/* where the two bodies just touch, along the line between them (each
							 * body as long as it reaches that way), and no further: he presses on
							 * him, he doesn't shove him (3.4a) */
							int kk = kf - 1;
							float gap = 0.02f - 0.02f * beat;   /* 0 to 1 cm: touching, both stepping to their own rhythm (8 cm counts) */
							float rr = G->rad + c->RA[kk] + gap;
							/* how far along the line he can come before his body meets the enemy's,
							 * found by halving (both bodies as they face) */
							float lo = 0.0f, hi = 1.0f;
							float ex = G->half * hx, ey = G->half * hy;
							for (int it = 0; it < 10; it++) {
								float m = (lo + hi) * 0.5f, px = tx + dx * m, py = ty + dy * m;
								float p1x, p1y, p2x, p2y;
								seg_closest(px - ex, py - ey, px + ex, py + ey,
									qx - c->HX[kk], qy - c->HY[kk], qx + c->HX[kk], qy + c->HY[kk], &p1x, &p1y, &p2x, &p2y);
								float sx = p2x - p1x, sy = p2y - p1y;
								if (sx * sx + sy * sy > rr * rr) lo = m; else hi = m;
							}
							/* where he would just touch him; he goes half the way there each step, so two
							 * men stepping up to each other meet instead of bouncing apart */
							float sx = tx + dx * lo, sy = ty + dy * lo;
							/* only into room: if one of his own already stands there, he stays
							 * behind him (riders have no ranks, but a horse can't ride through a horse) */
							if (G->kind == 2 && friend_near(c, G->side, (int)(G - c->gs), i, sx, sy, G->rad * 1.8f, qx, qy,
								sqrtf((qx - G->x[i]) * (qx - G->x[i]) + (qy - G->y[i]) * (qy - G->y[i])), G->half * 2.0f)) up = -1;
							else {
								tx = sx; ty = sy;   /* (3.4e: where he wants to be; his legs take him there) */
								up = 1; wk = W_PLACE; vpx = vpy = 0.0f;
								/* the point where he touches him goes with the enemy man: as that man goes away from
								 * him he follows at his speed, as a place moves on with what it is tied to (3.4e step a).
								 * Only away: two men stepping up to each other mustn't carry each other along, or a pair
								 * could drift over the field together (3.4e step b, found 11 Dec 2026: pushers trailed
								 * the men they pushed back by 0.3-0.4 m and touched them only now and then) */
								float ux = dx / d, uy = dy / d, away = c->VX[kk] * ux + c->VY[kk] * uy;
								if (away > 0.0f) { if (away > vtop) away = vtop; vpx = away * ux; vpy = away * uy; }
							}
						}
					}
					/* (one of his own just before his place, up -1, or just before him: he stays behind him,
					 * as before; play, 9 Dec: riders of the ranks behind, riding round, were struck on the
					 * side by the enemy's other men and broke) */
					if (G->kind == 2 && G->press != 0.0f && up == 0 && !friend_ahead(c, G->side, g, i, G->x[i], G->y[i], hx, hy, RIDE_BEHIND)) {   /* (riding round for the enemy is the fight's, not the step-up's) */
							/* riders (3.4a: "they surge round an enemy, each rider riding in until he
							 * touches an enemy man; those who can't reach flow on round the sides"): one with
							 * nobody just before his place goes for the nearest
							 * enemy man free to strike near him, whichever way he stands, until their bodies just touch. Where his own men are in
							 * the way the body rules keep him out of them and he goes round (3.4c).
							 * (Found in play, 9 Dec: going only for an enemy within a few paces of his
							 * place and before its front, riders on a group's side or rear stood off it.) */
							float ox = G->x[i], oy = G->y[i];
							if (near_enemy_box(c, G->side, ox, oy, RIDE_IN_REACH) && (kf = nearest_free_foe(c, G, ox, oy, RIDE_IN_REACH, &qx, &qy))) {
								float dx = qx - ox, dy = qy - oy, d = sqrtf(dx * dx + dy * dy);
								/* one of his own just before him on the way: he waits in his rank behind him, calm
								 * (your words, 12 Dec 2026: the cavalry calmly cover the back row; found: the ranks
								 * behind milled about, each crossing his own front rank for a free man further on) */
								if (d > 1e-4f && friend_ahead(c, G->side, g, i, ox, oy, dx / d, dy / d, RIDE_BEHIND)) d = 0.0f;
								if (d > 1e-4f) {
									float gap = 0.02f - 0.02f * beat;
									float lo = 0.0f, hi = 1.0f;
									/* he turns his horse to him only if he is off to the side: one already before him
									 * (within RIDE_KEEP_FACE of the way he faces) he rides at as he faces, so the
									 * enemy men beside that one meet his front, not his side (play, 9 Dec: riders
									 * turning to face one man in a line were struck on the side by the next) */
									float fx = cosf(G->f[i]), fy = sinf(G->f[i]), face = G->f[i];
									if (dx * fx + dy * fy < RIDE_KEEP_FACE * d) { fx = dx / d; fy = dy / d; face = atan2f(dy, dx); }
									float ex = G->half * fx, ey = G->half * fy;
									/* how far he can ride before his body meets that man or any beside him (he stops where he
									 * first touches the enemy, not in the gaps between their men; play, 9 Dec) */
									int nb[RIDE_NEAR_MAX]; int nn = enemies_near(c, G->side, qx, qy, RIDE_NEAR_R, nb, RIDE_NEAR_MAX);
									for (int it = 0; it < 12; it++) {
										float m = (lo + hi) * 0.5f, px = ox + dx * m, py = oy + dy * m;
										int hit = 0;
										for (int z = 0; z < nn && !hit; z++) {
											int kk = nb[z]; float rr = G->rad + c->RA[kk] + gap;
											float p1x, p1y, p2x, p2y;
											seg_closest(px - ex, py - ey, px + ex, py + ey,
												c->X[kk] - c->HX[kk], c->Y[kk] - c->HY[kk], c->X[kk] + c->HX[kk], c->Y[kk] + c->HY[kk], &p1x, &p1y, &p2x, &p2y);
											float sx = p2x - p1x, sy = p2y - p1y;
											if (sx * sx + sy * sy <= rr * rr) hit = 1;
										}
										if (hit) hi = m; else lo = m;
									}
									float sx = ox + dx * lo, sy = oy + dy * lo;
									tx = sx; ty = sy;   /* (3.4e: where he wants to be; his legs take him there) */
									tf = face;
									up = 1; wk = W_PLACE; vpx = vpy = 0.0f;
								}
							} else if (G->tgt >= 0 && !near_enemy_box(c, G->side, tx, ty, RIDE_IN_REACH) && nearest_enemy_ground(c, G->side, G->tgt, ox, oy, RIDE_FAR, &qx, &qy)) {
								/* none near him, and none near his place in the line either (he would wait there out of the
								 * fight): he rides round for the enemy he fights. A rider whose place is near the enemy
								 * takes his place first, and rides in from there (play, 9 Dec: riders coming up from a
								 * column went straight at the enemy and piled into one heap) */
								float dx = qx - ox, dy = qy - oy;
								if (dx * dx + dy * dy > 1e-4f) { tx = qx; ty = qy; tf = atan2f(dy, dx); up = 1; wk = W_PLACE; vpx = vpy = 0.0f; }
							}					}
					if (up == 0 && G->flow && G->kind == 0) {
						/* engaged foot (3.4b): open ground before him, he walks into it; in the
						 * ranks only toward an enemy well before his place (closing two lines is
						 * the group's), loose toward any before him */
						if (flow_man(c, G, g, i, loose ? G->x[i] : tx, loose ? G->y[i] : ty, hx, hy, loose ? 0.0f : FLOW_MIN, &tx, &ty, &tf)) { up = 2; wk = W_PLACE; vpx = vpy = 0.0f; }
					}
					if (up == 0 && loose) up = 3;   /* loose with nobody to go for: he stands */
					if (up == 0) {
						/* the rest lean in behind the fighters; but a man of the back rank with an
						 * enemy at his back doesn't lean away from him: he stands and takes it */
						int held = 0;
						if ((G->files < 0 ? (i < G->nfill && (G->fbh[i] < 0 || G->fbh[i] >= G->n)) : i >= G->n - G->files) && !edge_man) {
							float bx, by;
							if (nearest_foe(c, G->side, -1, tx, ty, 1.6f, &bx, &by) && (bx - tx) * hx + (by - ty) * hy < 0.0f) held = 1;
						}
						if (!held && G->press != 0.0f) { float push = G->press * beat; tx += hx * push; ty += hy * push; }
						else if (G->press == 0.0f && G->speed > 0.05f && G->mode != M_SURGE) {
							/* not fighting, nobody to step up to: on the march he drifts round his place, as below */
							tx += sinf(c->time * 0.9f + (float)(i % 37) * 1.7f) * 0.14f;
							ty += cosf(c->time * 0.7f + (float)(i % 41) * 2.3f) * 0.14f;
						}
					}
				} else if (G->speed > 0.05f && G->mode != M_SURGE) {
					/* on the march each drifts a little round his place, at most 20 cm (3.4) */
					tx += sinf(c->time * 0.9f + (float)(i % 37) * 1.7f) * 0.14f;
					ty += cosf(c->time * 0.7f + (float)(i % 41) * 2.3f) * 0.14f;
				}
				if (G->mode == M_SURGE) {
					/* riders: each goes for the nearest enemy man before him (water round a rock) */
					Group *T = G->tgt >= 0 && G->tgt < c->ng && c->gs[G->tgt].used ? &c->gs[G->tgt] : NULL;
					float reach = 40.0f;
					int near_box = T == NULL || (G->x[i] > T->bx0 - reach && G->x[i] < T->bx1 + reach && G->y[i] > T->by0 - reach && G->y[i] < T->by1 + reach);
					float qx, qy;
					if (near_box && nearest_foe(c, G->side, G->tgt, G->x[i], G->y[i], reach, &qx, &qy)) {
						tx = qx; ty = qy; tf = atan2f(qy - G->y[i], qx - G->x[i]);
						wk = W_PLACE; vpx = vpy = 0.0f;
					}
				}
			}
			G->tx[i] = tx; G->ty[i] = ty; G->tf[i] = tf; G->wk[i] = wk; G->vpx[i] = vpx; G->vpy[i] = vpy;
		}
	}
}

/* ------------------------------------------------------------------ the way out (8.6) */
/* Your words, 11 Dec 2026: "each man must run for the nearest gap and when they leave they must
 * still leave as a group and position elsewhere far enough from where any group could reach
 * them." The group is given the place it gathers at (goal). Over the ground where it broke a map
 * is drawn, F_CELL a square: squares where an enemy man stands (as wide as his body and ours: a
 * square left open is one a man of ours fits through) are shut; every other square holds the
 * length of the shortest way from it, through open squares, out of the map and on to the goal.
 * Each man runs downhill on it: through whatever gap is nearest for him. Out of the map he runs
 * straight for the goal. Drawn again every F_EVERY s, as the enemy moves. */
#define F_CELL 0.5f
#define F_MARGIN 25.0f
#define F_TOUCH 6.0f    /* m: an enemy man this near the ground on the map is part of what hems them in (a few paces; estimate) */
#define F_MOST 200000
#define F_EVERY 0.5f
#define F_INF 1e30f

static void flee_shut(Group *G, float px, float py, float r) {
	float rr = r + G->fcs;
	int x0 = (int)floorf((px - rr - G->fx0) / G->fcs), x1 = (int)floorf((px + rr - G->fx0) / G->fcs);
	int y0 = (int)floorf((py - rr - G->fy0) / G->fcs), y1 = (int)floorf((py + rr - G->fy0) / G->fcs);
	if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0; if (x1 >= G->fw) x1 = G->fw - 1; if (y1 >= G->fh) y1 = G->fh - 1;
	for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) {
		float cx = G->fx0 + (x + 0.5f) * G->fcs - px, cy = G->fy0 + (y + 0.5f) * G->fcs - py;
		float rc = r + G->fcs * 0.70710678f;   /* (any part of the square within reach of his body: a gap narrower than a man is no way) */
		if (cx * cx + cy * cy <= rc * rc) G->fd[y * G->fw + x] = -1.0f;
	}
}

static void flee_push(Group *G, int *heap, int *hn, int q) {
	int i = (*hn)++; heap[i] = q;
	while (i > 0) { int p = (i - 1) / 2; if (G->fd[heap[p]] <= G->fd[heap[i]]) break; int t = heap[p]; heap[p] = heap[i]; heap[i] = t; i = p; }
}
/* the shortest ways, spreading from the squares already in the heap through every open square */
static void flee_push(Group *G, int *heap, int *hn, int q);
static int flee_seed_gap(Group *G, int *heap, int nc, int q) {
	int r = (int)ceilf(GAP_R / G->fcs), x0 = q % G->fw, y0 = q / G->fw, hn = 0;
	for (int k = 0; k < nc; k++) if (G->fd[k] >= 0.0f) G->fd[k] = F_INF;
	for (int y = y0 - r; y <= y0 + r; y++) for (int x = x0 - r; x <= x0 + r; x++) {
		if (x < 0 || y < 0 || x >= G->fw || y >= G->fh || (x - x0) * (x - x0) + (y - y0) * (y - y0) > r * r) continue;
		int k = y * G->fw + x;
		if (G->fd[k] < 0.0f || !(G->fd1[k] < F_INF)) continue;
		G->fd[k] = G->fd1[k]; flee_push(G, heap, &hn, k);
	}
	return hn;
}
static void flee_run_heap(Group *G, int *heap, int hn, int nc) {
	static const int ddx[8] = { 1, -1, 0, 0, 1, 1, -1, -1 }, ddy[8] = { 0, 0, 1, -1, 1, -1, 1, -1 };
	while (hn > 0) {
		int q = heap[0]; heap[0] = heap[--hn];
		{ int i = 0; for (;;) { int l = 2 * i + 1, r2 = l + 1, m = i; if (l < hn && G->fd[heap[l]] < G->fd[heap[m]]) m = l; if (r2 < hn && G->fd[heap[r2]] < G->fd[heap[m]]) m = r2; if (m == i) break; int t = heap[m]; heap[m] = heap[i]; heap[i] = t; i = m; } }
		float dq = G->fd[q]; int x = q % G->fw, y = q / G->fw;
		for (int d = 0; d < 8; d++) {
			int nx = x + ddx[d], ny = y + ddy[d];
			if (nx < 0 || ny < 0 || nx >= G->fw || ny >= G->fh) continue;
			int nq = ny * G->fw + nx;
			if (G->fd[nq] < 0.0f) continue;
			if (d >= 4 && (G->fd[y * G->fw + nx] < 0.0f || G->fd[ny * G->fw + x] < 0.0f)) continue;   /* (no slipping between two shut squares corner to corner) */
			float nd = dq + G->fcs * (d < 4 ? 1.0f : 1.41421356f);
			if (nd < G->fd[nq]) { G->fd[nq] = nd; if (hn < nc * 2) flee_push(G, heap, &hn, nq); }
		}
	}
}
/* The same shortest ways, found by rings of half a square (13 Dec 2026, 3.6: the heap took 13 ms of the
 * frame a group broke in). Squares within half a square of each other cannot shorten each other's way
 * (every step is at least a square), so each ring is done in any order; every square ends with the one
 * shortest way the heap found, to the last bit (checked square by square over whole battles). */
static int *fr_b[8]; static int fr_n[8], fr_cap[8];
static float *fr_seed; static int fr_seed_cap;
static void fr_add(int k, int q) {
	if (fr_n[k] == fr_cap[k]) { fr_cap[k] = fr_cap[k] ? fr_cap[k] * 2 : 4096; fr_b[k] = (int *)realloc(fr_b[k], sizeof(int) * (size_t)fr_cap[k]); }
	fr_b[k][fr_n[k]++] = q;
}
static float *fr_key;
static int fr_cmp(const void *a, const void *b) { float x = fr_key[*(const int *)a], y = fr_key[*(const int *)b]; return (x > y) - (x < y); }
static void flee_run_rings(Group *G, int *heap, int hn, int nc) {
	static const int ddx[8] = { 1, -1, 0, 0, 1, 1, -1, -1 }, ddy[8] = { 0, 0, 1, -1, 1, -1, 1, -1 };
	(void)nc;
	if (hn <= 0) return;
	float bw = G->fcs * 0.5f;
	if (hn > fr_seed_cap) { fr_seed_cap = hn; fr_seed = (float *)realloc(fr_seed, sizeof(float) * (size_t)hn); }
	fr_key = G->fd; qsort(heap, (size_t)hn, sizeof(int), fr_cmp);
	for (int i = 0; i < hn; i++) fr_seed[i] = G->fd[heap[i]];
	for (int k = 0; k < 8; k++) fr_n[k] = 0;
	int si = 0, live = 0;
	long cur = (long)floorf(fr_seed[0] / bw);
	for (;;) {
		while (si < hn && (long)floorf(fr_seed[si] / bw) <= cur) {
			int q = heap[si++];
			if ((long)floorf(G->fd[q] / bw) == cur) { fr_add((int)(cur & 7), q); live++; }
		}
		int k = (int)(cur & 7);
		for (int i = 0; i < fr_n[k]; i++) {
			int q = fr_b[k][i]; live--;
			float dq = G->fd[q];
			if ((long)floorf(dq / bw) != cur) continue;   /* (since put nearer: done already) */
			int x = q % G->fw, y = q / G->fw;
			for (int d = 0; d < 8; d++) {
				int nx = x + ddx[d], ny = y + ddy[d];
				if (nx < 0 || ny < 0 || nx >= G->fw || ny >= G->fh) continue;
				int nq = ny * G->fw + nx;
				if (G->fd[nq] < 0.0f) continue;
				if (d >= 4 && (G->fd[y * G->fw + nx] < 0.0f || G->fd[ny * G->fw + x] < 0.0f)) continue;
				float nd = dq + G->fcs * (d < 4 ? 1.0f : 1.41421356f);
				if (nd < G->fd[nq]) { G->fd[nq] = nd; fr_add((int)(((long)floorf(nd / bw)) & 7), nq); live++; }
			}
		}
		fr_n[k] = 0;
		if (live == 0) { if (si >= hn) break; cur = (long)floorf(fr_seed[si] / bw); }
		else cur++;
	}
}
#ifdef FLEE_CHECK
static long fr_checked, fr_differ;
#endif
static void flee_run(Group *G, int *heap, int hn, int nc) {
#ifdef FLEE_CHECK
	float *s0 = (float *)malloc(sizeof(float) * (size_t)nc), *s1 = (float *)malloc(sizeof(float) * (size_t)nc);
	int *h2 = (int *)malloc(sizeof(int) * (size_t)nc * 2);
	memcpy(s0, G->fd, sizeof(float) * (size_t)nc); memcpy(h2, heap, sizeof(int) * (size_t)hn);
	flee_run_heap(G, h2, hn, nc);
	memcpy(s1, G->fd, sizeof(float) * (size_t)nc); memcpy(G->fd, s0, sizeof(float) * (size_t)nc);
	flee_run_rings(G, heap, hn, nc);
	fr_checked++;
	if (memcmp(s1, G->fd, sizeof(float) * (size_t)nc) != 0) { fr_differ++; int m = 0; for (int q = 0; q < nc; q++) if (s1[q] != G->fd[q]) m++; fprintf(stderr, "FLEE_DIFFER %d squares of %d\n", m, nc); }
	if (fr_checked % 20 == 0) fprintf(stderr, "FLEE_CHECKED %ld differ %ld\n", fr_checked, fr_differ);
	free(s0); free(s1); free(h2);
#else
	flee_run_rings(G, heap, hn, nc);
#endif
}
static void flee_map(Crowd *c, Group *G) {
	if (G->n <= 0) return;
	if (!G->fset) {   /* the ground where it broke: its men, and room round them */
		float bx0 = 1e30f, by0 = 1e30f, bx1 = -1e30f, by1 = -1e30f;
		for (int i = 0; i < G->n; i++) {
			if (G->x[i] < bx0) bx0 = G->x[i]; if (G->x[i] > bx1) bx1 = G->x[i];
			if (G->y[i] < by0) by0 = G->y[i]; if (G->y[i] > by1) by1 = G->y[i];
		}
		/* and the enemy lines hemming them in, to their ends: every enemy man within F_TOUCH of the ground taken in so
		 * far, again and again till no more come in. Found 16 Dec 2026: riders 240 m wide charged a block 150 m wide
		 * in the back; the map ended 25 m past the block, still under the riders' line, so the way out led off its
		 * edge there, and from there each man ran straight for home, into the riders' backs, and the block was
		 * wedged under them for minutes. The way round the end of their line has to be on the map. */
		for (int grow = 1, it = 0; grow && it < 40; it++) {
			grow = 0;
			for (int h = 0; h < c->ng; h++) {
				Group *H = &c->gs[h];
				if (!H->used || H->n == 0 || H->side == G->side) continue;
				if (H->bx1 + F_TOUCH < bx0 || H->bx0 - F_TOUCH > bx1 || H->by1 + F_TOUCH < by0 || H->by0 - F_TOUCH > by1) continue;
				for (int i = 0; i < H->n; i++) {
					float px = H->x[i], py = H->y[i];
					if (px < bx0 - F_TOUCH || px > bx1 + F_TOUCH || py < by0 - F_TOUCH || py > by1 + F_TOUCH) continue;
					if (px < bx0) { bx0 = px; grow = 1; } if (px > bx1) { bx1 = px; grow = 1; }
					if (py < by0) { by0 = py; grow = 1; } if (py > by1) { by1 = py; grow = 1; }
				}
			}
		}
		bx0 -= F_MARGIN; by0 -= F_MARGIN; bx1 += F_MARGIN; by1 += F_MARGIN;
		float cs = F_CELL;
		while (((bx1 - bx0) / cs + 1.0f) * ((by1 - by0) / cs + 1.0f) > (float)F_MOST) cs *= 1.25f;
		G->fcs = cs; G->fx0 = bx0; G->fy0 = by0;
		G->fw = (int)ceilf((bx1 - bx0) / cs); G->fh = (int)ceilf((by1 - by0) / cs);
		if (G->fw < 1) G->fw = 1; if (G->fh < 1) G->fh = 1;
		G->fset = 1; G->fexq = -1;
		for (int i = 0; i < G->n; i++) G->fpass[i] = 0;
	}
	int nc = G->fw * G->fh;
	if (nc > G->fcap) { G->fd = realloc(G->fd, (size_t)nc * sizeof(float)); G->fd1 = realloc(G->fd1, (size_t)nc * sizeof(float)); G->fcap = nc; }
	for (int q = 0; q < nc; q++) G->fd[q] = F_INF;
	float mx1 = G->fx0 + G->fw * G->fcs, my1 = G->fy0 + G->fh * G->fcs;
	for (int h = 0; h < c->ng; h++) {   /* the enemy's men shut their squares */
		Group *H = &c->gs[h];
		if (!H->used || H->n == 0 || H->side == G->side) continue;
		float reach = H->half + H->rad + G->rad + 2.0f;
		if (H->bx1 + reach < G->fx0 || H->bx0 - reach > mx1 || H->by1 + reach < G->fy0 || H->by0 - reach > my1) continue;
		float r = H->rad + G->rad;
		for (int i = 0; i < H->n; i++) {
			float px = H->x[i], py = H->y[i];
			if (px < G->fx0 - reach || px > mx1 + reach || py < G->fy0 - reach || py > my1 + reach) continue;
			if (H->half > 0.0f) {   /* a horse: along his length */
				float hx = cosf(H->f[i]) * H->half, hy = sinf(H->f[i]) * H->half;
				for (int s = -2; s <= 2; s++) flee_shut(G, px + hx * s * 0.5f, py + hy * s * 0.5f, r);
			} else flee_shut(G, px, py, r);
		}
		/* and the lines between them: the grid's ties, the walls no man of ours crosses (net_task, by the same
		 * test). Found 16 Dec 2026: a block held in front and charged in the back by riders broke and fled; the
		 * map found holes between the horses straight back, the riders' ties held every man at them, and the
		 * whole block stood wedged there for good with both its sides open (your words: "there's two wide gaps
		 * to their left and right"). A gap counts only if a man fits through it (8.6): through a tie none does. */
		if (H->k0 >= 0 && H->lset) {
			for (int i = 0; i < H->n; i++) for (int s = 0; s < 4; s += 2) {
				int j = H->ln[i * 4 + s]; if (j < 0 || j >= H->n) continue;
				float ax = H->x[i], ay = H->y[i], bx = H->x[j], by = H->y[j];
				if ((ax < G->fx0 - reach && bx < G->fx0 - reach) || (ax > mx1 + reach && bx > mx1 + reach)
					|| (ay < G->fy0 - reach && by < G->fy0 - reach) || (ay > my1 + reach && by > my1 + reach)) continue;
				float lx = bx - ax, ly = by - ay, ll = sqrtf(lx * lx + ly * ly);
				float lmost = fminf(H->lm[i * 4 + s] + 0.05f, GRID_WALL);
				if (ll > lmost || ll < 1e-3f) continue;
				int steps = (int)ceilf(ll / (G->fcs * 0.5f));
				for (int t = 1; t < steps; t++) flee_shut(G, ax + lx * t / steps, ay + ly * t / steps, G->rad);
			}
		}
	}
	/* the shortest way out: from the map's edge (and the goal, if on it) inward */
	int *heap = (int *)malloc(sizeof(int) * (size_t)nc * 2); int hn = 0;
	if (!heap) return;
	for (int y = 0; y < G->fh; y++) for (int x = 0; x < G->fw; x++) {
		int q = y * G->fw + x;
		if (G->fd[q] < 0.0f) continue;
		int edge = x == 0 || y == 0 || x == G->fw - 1 || y == G->fh - 1;
		float cx = G->fx0 + (x + 0.5f) * G->fcs, cy = G->fy0 + (y + 0.5f) * G->fcs;
		float to = sqrtf((cx - G->gx) * (cx - G->gx) + (cy - G->gy) * (cy - G->gy));
		if (!G->goal) to = 0.0f;   /* (no place yet: just out, by the nearest gap) */
		if (edge || (G->goal && to < G->fcs)) { G->fd[q] = to; if (hn < nc * 2) flee_push(G, heap, &hn, q); }
	}
	flee_run(G, heap, hn, nc);
	memcpy(G->fd1, G->fd, (size_t)nc * sizeof(float));
	/* One gap for the whole group, not one each (your words, 12 Dec 2026: "The enemies see a gap and
	 * they only choose one gap. Not multiple ... and the rest follow"): the way out of the man nearest
	 * the group's middle is followed down; the gap is where it last squeezes past the enemy (a shut square
	 * within a metre), 2 m on. The map (fd) is drawn again to that one gap: every man runs to it, and
	 * once through it (within 3 m of it) on by the way out from anywhere (fd1). Found 12 Dec 2026: with
	 * only one way off the map, a long block's men still left by both its ends, both leading there. */
	{
		float sx = 0.0f, sy = 0.0f;
		for (int i = 0; i < G->n; i++) { sx += G->x[i]; sy += G->y[i]; }
		sx /= G->n; sy /= G->n;
		int lead = -1; float bd = 1e30f;
		for (int i = 0; i < G->n; i++) {
			int x = (int)floorf((G->x[i] - G->fx0) / G->fcs), y = (int)floorf((G->y[i] - G->fy0) / G->fcs);
			if (x < 0 || y < 0 || x >= G->fw || y >= G->fh) continue;
			float v = G->fd[y * G->fw + x];
			if (v < 0.0f || v >= F_INF) continue;
			float dd = (G->x[i] - sx) * (G->x[i] - sx) + (G->y[i] - sy) * (G->y[i] - sy);
			if (dd < bd) { bd = dd; lead = y * G->fw + x; }
		}
		if (G->fexq >= 0 && G->fexq < nc && G->fd[G->fexq] >= 0.0f && G->fd[G->fexq] < F_INF) lead = -2;   /* (the gap chosen is still open: they keep to it; found 12 Dec 2026, from a long block's middle the two ends were near alike and the choice flipped, so its men left by both) */
		if (lead == -2) {
			hn = flee_seed_gap(G, heap, nc, G->fexq);
			flee_run(G, heap, hn, nc);
		} else if (lead >= 0) {
			static const int ddx[8] = { 1, -1, 0, 0, 1, 1, -1, -1 }, ddy[8] = { 0, 0, 1, -1, 1, -1, 1, -1 };
			int q = lead;
			for (int steps = 0; steps < nc; steps++) {   /* downhill to where his way leaves the map (or reaches the goal) */
				int x = q % G->fw, y = q / G->fw, best = -1; float bv = G->fd[q];
				for (int d = 0; d < 8; d++) {
					int nx = x + ddx[d], ny = y + ddy[d];
					if (nx < 0 || ny < 0 || nx >= G->fw || ny >= G->fh) continue;
					int nq = ny * G->fw + nx;
					if (G->fd[nq] < 0.0f) continue;
					if (d >= 4 && (G->fd[y * G->fw + nx] < 0.0f || G->fd[ny * G->fw + x] < 0.0f)) continue;
					if (G->fd[nq] < bv) { bv = G->fd[nq]; best = nq; }
				}
				if (best < 0) break;
				q = best;
			}
			{   /* walk the way again, to the last squeeze on it, then 2 m on */
				int p = lead, last = -1, after = 0, gq = q;
				for (int steps = 0; steps < nc && p >= 0; steps++) {
					/* squeezed: enemies within 1.5 m on two opposite sides of him (a gap is between enemies; an
					 * enemy on one side only is a wall to run along: found 12 Dec 2026, taking the last enemy
					 * passed as the gap put it beyond our block's far corner) */
					int x = p % G->fw, y = p / G->fw, near = 0, sN = 0, sS = 0, sE = 0, sW = 0, rr = (int)ceilf(1.5f / G->fcs);
					for (int yy = y - rr; yy <= y + rr; yy++) for (int xx = x - rr; xx <= x + rr; xx++)
						if (xx >= 0 && yy >= 0 && xx < G->fw && yy < G->fh && G->fd[yy * G->fw + xx] < 0.0f) {
							if (yy < y) sN = 1; if (yy > y) sS = 1; if (xx < x) sW = 1; if (xx > x) sE = 1;
						}
					near = (sN && sS) || (sE && sW);
					if (near) { last = p; after = 0; } else if (last >= 0 && ++after == (int)(2.0f / G->fcs)) { gq = p; }
					if (p == q) break;
					int best = -1; float bv = G->fd[p];
					for (int d = 0; d < 8; d++) {
						int nx = x + ddx[d], ny = y + ddy[d];
						if (nx < 0 || ny < 0 || nx >= G->fw || ny >= G->fh) continue;
						int nq = ny * G->fw + nx;
						if (G->fd[nq] < 0.0f) continue;
						if (d >= 4 && (G->fd[y * G->fw + nx] < 0.0f || G->fd[ny * G->fw + x] < 0.0f)) continue;
						if (G->fd[nq] < bv) { bv = G->fd[nq]; best = nq; }
					}
					p = best;
				}
				if (last >= 0 && after < (int)(2.0f / G->fcs)) gq = q;   /* (squeezed to the very edge: the edge is the gap) */
				q = gq;
			}
			G->fexq = q;
			hn = flee_seed_gap(G, heap, nc, q);
			flee_run(G, heap, hn, nc);
		}
	}
	if (G->fexq >= 0) { G->gpx = G->fx0 + (G->fexq % G->fw + 0.5f) * G->fcs; G->gpy = G->fy0 + (G->fexq / G->fw + 0.5f) * G->fcs; }
	free(heap);
	G->fage = c->time;
}

/* the way the map sends a man at (px, py): (0, 0) if he stands on no way out at all */
static int flee_way_on(Group *G, const float *map, float px, float py, float *wx, float *wy);
static int flee_way(Group *G, float px, float py, float *wx, float *wy) { return flee_way_on(G, G->fd, px, py, wx, wy); }
static int flee_way_on(Group *G, const float *map, float px, float py, float *wx, float *wy) {
	int x = (int)floorf((px - G->fx0) / G->fcs), y = (int)floorf((py - G->fy0) / G->fcs);
	if (x < 0 || y < 0 || x >= G->fw || y >= G->fh) {   /* out of it: straight on */
		float dx = G->gx - px, dy = G->gy - py, l = sqrtf(dx * dx + dy * dy);
		if (l < 1e-4f) { *wx = *wy = 0.0f; return 1; }
		*wx = dx / l; *wy = dy / l; return 1;
	}
	float here = map[y * G->fw + x], best = here < 0.0f ? F_INF : here, sx = 0.0f, sy = 0.0f;
	int bx = -2, by = -2;
	for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
		if (!dx && !dy) continue;
		int nx = x + dx, ny = y + dy;
		float v;
		if (nx < 0 || ny < 0 || nx >= G->fw || ny >= G->fh) continue;
		v = map[ny * G->fw + nx];
		if (v < 0.0f || v >= F_INF) continue;
		float dl = (dx && dy) ? 1.41421356f : 1.0f;
		if (here >= 0.0f && here < F_INF && v < here) { sx += (here - v) / dl * dx / dl; sy += (here - v) / dl * dy / dl; }
		if (v < best) { best = v; bx = dx; by = dy; }
	}
	float l = sqrtf(sx * sx + sy * sy);
	if (l > 1e-5f) { *wx = sx / l; *wy = sy / l; return 1; }
	if (bx > -2) { float bl = sqrtf((float)(bx * bx + by * by)); *wx = bx / bl; *wy = by / bl; return 1; }
	*wx = *wy = 0.0f;
	return 0;
}

/* each man's target this step: every man on his own, so the men are shared out among the helpers */
static void targets(Crowd *c, float dt) {
	static TargetJob J;
	J.c = c; J.dt = dt; J.ntask = 0;
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		G->flowing = 0;
		for (int i0 = 0; i0 < G->n; i0 += TARGET_CHUNK) {
			if (J.ntask >= J.cap) {
				J.cap = J.cap ? J.cap * 2 : 256;
				J.tg = realloc(J.tg, (size_t)J.cap * sizeof(int)); J.ti = realloc(J.ti, (size_t)J.cap * sizeof(int));
			}
			J.tg[J.ntask] = g; J.ti[J.ntask] = i0; J.ntask++;
		}
	}
	par_for(J.ntask, targets_task, &J);
	for (int g = 0; g < c->ng; g++) { Group *G = &c->gs[g]; if (G->used && dt > 0.0f) { G->pax = G->ax; G->pay = G->ay; G->paa = G->aa; G->pset = 1; G->pwset = G->mode == M_WORLD ? (G->nw < G->n ? G->nw : G->n) : 0; } }
}

/* Seeing a bump coming (Game Design 3.4c, the body rules): a man steers round a friend he would
 * walk into within the next few seconds, judged by the time until they'd meet, not the distance
 * (Karamouzas, Skinner and Guy 2014: E = k / tau^2 * exp(-tau / T0); the push on him is minus
 * its gradient in his velocity). Each body as circles: a man one, a horse three along its length.
 * Read from where everyone stood and how fast they went at the start of the step, so the order
 * of the men doesn't matter. Enemies are left out: stepping up to them is a wish of its own. */
#define TTC_K 1.5f       /* the law's strength (m^2/s^2; the paper's fit) */
#define TTC_T0 3.0f      /* beyond about 3 s ahead people pay no heed (the paper) */
#define TTC_LOOK 3.0f    /* seconds ahead a man looks for friends */
#define TTC_FMAX 6.0f    /* the most it can change his speed, m/s each second */
#define TTC_RINGS 2      /* cells each way a man looks for friends */
#define TTC_MOVING 0.3f  /* only a man going faster than this (m/s) looks ahead; leaning and drifting men don't need to */
/* Each man near another, packed by cell in the order the hash lists them, so a man looking
 * round reads his neighbours from memory in a row (for speed only: the same numbers as the flat
 * lists). px, py: where each means to step; brought up to date after each part of the move. */
typedef struct { float x, y, vx, vy, hx, hy, ra, px, py; int k, s; } Near;
static Near *NB; static int nb_cap;
static void near_build_task(void *p, int t) {
	Crowd *c = (Crowd *)p;
	int q1 = (t + 1) * COPY_CHUNK; if (q1 > c->total) q1 = c->total;
	for (int q = t * COPY_CHUNK; q < q1; q++) {
		int k = c->cell_items[q]; Near *n = &NB[q];
		n->x = c->X[k]; n->y = c->Y[k]; n->vx = c->VX[k]; n->vy = c->VY[k];
		n->hx = c->HX[k]; n->hy = c->HY[k]; n->ra = c->RA[k]; n->px = n->x; n->py = n->y;
		n->k = k; n->s = c->S[k];
	}
}
static void near_build(Crowd *c) {
	if (nb_cap < c->total + 1) { nb_cap = c->total + 1; NB = realloc(NB, (size_t)nb_cap * sizeof(Near)); }
	par_for((c->total + COPY_CHUNK - 1) / COPY_CHUNK, near_build_task, c);
}
static void near_steps_task(void *p, int t) {
	Crowd *c = (Crowd *)p;
	int q1 = (t + 1) * COPY_CHUNK; if (q1 > c->total) q1 = c->total;
	for (int q = t * COPY_CHUNK; q < q1; q++) { Near *n = &NB[q]; n->px = c->PX[n->k]; n->py = c->PY[n->k]; }
}
static void near_steps(Crowd *c) { par_for((c->total + COPY_CHUNK - 1) / COPY_CHUNK, near_steps_task, c); }

/* a man of a group with friends of another near, himself within their reach (move) */
static int man_crowded(Crowd *c, Group *G, float x, float y) {
	if (G->crowded > 8) return 1;
	for (int j = 0; j < G->crowded; j++) {
		Group *H = &c->gs[G->nbr[j]];
		float m = TTC_RINGS * c->cell + G->half + G->rad + H->half + H->rad;
		if (x > H->bx0 - m && x < H->bx1 + m && y > H->by0 - m && y < H->by1 + m) return 1;
	}
	return 0;
}
static void avoid(Crowd *c, Group *G, int self, float px, float py, float f, float dt, float *vx, float *vy) {
	float sp = sqrtf(*vx * *vx + *vy * *vy);
	float reach = 2.0f * (G->rad + G->half) + sp * TTC_LOOK;
	if (reach > 8.0f) reach = 8.0f;
	float inv = 1.0f / c->cell;
	int mask = c->hcap - 1;
	float lr = reach > TTC_RINGS * c->cell ? TTC_RINGS * c->cell : reach;   /* (for speed) */
	int x0 = (int)floorf((px - lr) * inv), x1 = (int)floorf((px + lr) * inv);
	int y0 = (int)floorf((py - lr) * inv), y1 = (int)floorf((py + lr) * inv);
	float hx = cosf(f) * G->half, hy = sinf(f) * G->half;
	int np = G->half > 0.3f ? 3 : 1;
	float fx = 0.0f, fy = 0.0f;
	for (int yy = y0; yy <= y1; yy++) for (int xx = x0; xx <= x1; xx++) {
		uint32_t h = cell_hash(xx, yy, mask);
		for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
			const Near *n = &NB[q];
			if (n->s != G->side || n->k == self) continue;
			float rvx = *vx - n->vx, rvy = *vy - n->vy;
			float a = rvx * rvx + rvy * rvy;
			if (a < 0.01f) continue;   /* within 0.1 m/s of his way and pace: a bump that slow the bodies rule takes */
			float ex = px - n->x, ey = py - n->y;
			if (ex * ex + ey * ey > lr * lr) continue;
			float hk = fabsf(n->hx) + fabsf(n->hy);
			{
				/* (their middles never come within both bodies' reach in the time he looks ahead: no bump) */
				float rmax = G->rad + G->half + n->ra + hk;
				float t = -(ex * rvx + ey * rvy) / a;
				if (t < 0.0f) t = 0.0f; else if (t > TTC_LOOK) t = TTC_LOOK;
				float cx = ex + rvx * t, cy = ey + rvy * t;
				if (cx * cx + cy * cy > rmax * rmax) continue;
			}
			int nq = hk > 0.3f ? 3 : 1;
			/* the pair of points (his and the friend's) that would meet first */
			float best = 1e9f, bnx = 0.0f, bny = 0.0f, bnv = 0.0f;
			for (int s = 0; s < np; s++) for (int u = 0; u < nq; u++) {
				float os = np == 3 ? (float)(s - 1) : 0.0f, ou = nq == 3 ? (float)(u - 1) : 0.0f;
				float wx = ex + hx * os - n->hx * ou, wy = ey + hy * os - n->hy * ou;
				float r = G->rad + n->ra + (np == 1 ? G->half : 0.0f) + (nq == 1 ? hk : 0.0f);
				float b = wx * rvx + wy * rvy;
				if (b >= 0.0f) continue;   /* drawing apart */
				float cc = wx * wx + wy * wy - r * r;
				if (cc <= 0.0f) continue;  /* already touching: the bodies rule takes over */
				float disc = b * b - a * cc;
				if (disc <= 0.0f) continue;   /* they'd pass clear */
				float tau = (-b - sqrtf(disc)) / a;
				if (tau <= 0.0f || tau > TTC_LOOK || tau >= best) continue;
				float nx = wx + rvx * tau, ny = wy + rvy * tau;   /* from him to... the way he must give, at the meeting */
				best = tau; bnx = nx; bny = ny; bnv = nx * rvx + ny * rvy;
			}
			if (best > TTC_LOOK || bnv >= -1e-5f) continue;
			/* F = -dE/dv = k e^(-tau/T0) (2/tau + 1/T0) / (tau (-n.v)) n */
			float m = TTC_K * expf(-best / TTC_T0) * (2.0f / best + 1.0f / TTC_T0) / (best * -bnv);
			fx += bnx * m; fy += bny * m;
		}
	}
	float fl = sqrtf(fx * fx + fy * fy);
	if (fl > TTC_FMAX) { fx *= TTC_FMAX / fl; fy *= TTC_FMAX / fl; }
	*vx += fx * dt; *vy += fy * dt;
}

/* ------------------------------------------------------------------ the one law of motion (3.4e) */
/* Decided 11 Dec 2026 (Game Design 3.4e): every body has a weight and a speed. Every step his legs
 * push him toward what he wants, never more than his feet can give (P_MU of his weight); the
 * bodies he touches push him back (collide); he moves by all of it over his weight. Nothing else
 * moves a body. His legs (Helbing, Farkas and Vicsek 2000): force = his mass times the speed he
 * wants less the speed he has, over P_TAU. A way to go (W_WAY): the speed he wants is that way at
 * his pace. A place (W_PLACE): he wants the speed that takes him to it and stops him on it, moving
 * on with it as it moves, without overshooting (critically damped, LEG_W; found 11 Dec on one man:
 * shoved 0.3 m he is back in about 1.3 s, a group marching off lags under 6 cm); coming on faster
 * than he could stop, he brakes. No intent at friends (3.4e rule 4): his legs never drive him
 * closer than FRIEND_GAP to a friend, nor closer than he already is (legs_clear); a friend
 * stepping into him is the friend's to stop, and a shove can still close him up. */
#define LEG_W 3.0f        /* how briskly a man steps onto his place (1/s, critically damped) */
#define LEG_BRAKE 0.8f    /* he plans his stop on this share of what his feet give */
#define LEG_AMAX (0.7f * 9.81f)   /* the most his feet give, over his weight (P_MU g, m/s^2) */
static void legs(Crowd *c, Group *G, int i, float dt, float top, float *ovx, float *ovy) {
	float vx = G->vx[i], vy = G->vy[i], ax, ay;
	float ex = G->tx[i] - G->x[i], ey = G->ty[i] - G->y[i], d = sqrtf(ex * ex + ey * ey);
	if (G->wk[i] == W_WAY) {
		float ux = ex / dt, uy = ey / dt, ul = sqrtf(ux * ux + uy * uy);
		if (ul > top) { ux *= top / ul; uy *= top / ul; }
		ax = (ux - vx) / 0.5f; ay = (uy - vy) / 0.5f;   /* (P_TAU) */
	} else {
		float px = G->vpx[i], py = G->vpy[i];
		ax = LEG_W * LEG_W * ex + 2.0f * LEG_W * (px - vx); ay = LEG_W * LEG_W * ey + 2.0f * LEG_W * (py - vy);
		if (d > LEG_AMAX / (LEG_W * LEG_W)) {   /* (only beyond where his steady step can stop him: within it, braking hard on a few millimetres makes him chatter) */
			float nx = ex / d, ny = ey / d, rel = (vx - px) * nx + (vy - py) * ny;
			if (rel > 0.0f && rel * rel > 2.0f * LEG_BRAKE * LEG_AMAX * d) { ax = -nx * LEG_AMAX; ay = -ny * LEG_AMAX; }
		}
	}
	float al = sqrtf(ax * ax + ay * ay);
	if (al > LEG_AMAX) { ax *= LEG_AMAX / al; ay *= LEG_AMAX / al; }
	float nvx = vx + ax * dt, nvy = vy + ay * dt;
	/* his legs take him no faster than his pace (shoved faster, they only slow him) */
	float s0 = sqrtf(vx * vx + vy * vy), s1 = sqrtf(nvx * nvx + nvy * nvy), lim = top > s0 ? top : s0;
	if (s1 > lim && s1 > 1e-6f) { nvx *= lim / s1; nvy *= lim / s1; }
	*ovx = nvx; *ovy = nvy;
}
/* how near (bodies' gap, m) his body at (px, py) facing f comes to any friend where each stood at the start of the step */
static float friend_gap_at(Crowd *c, Group *G, int self, float px, float py, float f) {
	float inv = 1.0f / c->cell; int mask = c->hcap - 1;
	float hx = cosf(f) * G->half, hy = sinf(f) * G->half, best = 1e9f;
	int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv);
	for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
		uint32_t h = cell_hash(cx + dx, cy + dy, mask);
		for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
			const Near *n = &NB[q];
			if (n->s != G->side || n->k == self) continue;
			float lim = G->half + G->rad + fabsf(n->hx) + fabsf(n->hy) + n->ra + FRIEND_GAP;
			float ex = n->x - px, ey = n->y - py;
			if (ex * ex + ey * ey > lim * lim) continue;
			float p1x, p1y, p2x, p2y;
			seg_closest(px - hx, py - hy, px + hx, py + hy, n->x - n->hx, n->y - n->hy, n->x + n->hx, n->y + n->hy, &p1x, &p1y, &p2x, &p2y);
			float g = sqrtf((p2x - p1x) * (p2x - p1x) + (p2y - p1y) * (p2y - p1y)) - G->rad - n->ra;
			if (g < best) best = g;
		}
	}
	return best;
}
/* no intent at friends: his own speed toward each friend near him is cut to what keeps FRIEND_GAP
 * between them, and no closer than they already are; every friend near him at once (cutting for one
 * can push him toward another: found 11 Dec, a rider between two friends crept into one). If no
 * speed found keeps clear of them all, he stands: standing never closes on anyone. */
#define LC_MOST 16
/* no way forward keeps clear of them all: he brakes as hard as his feet give, from the speed he had (a
 * galloping horse doesn't stop dead in a tenth of a second: found 12 Dec 2026, he used to) */
static void legs_brake(float v0x, float v0y, float dt, float *vx, float *vy) {
	float s = sqrtf(v0x * v0x + v0y * v0y), cut = LEG_AMAX * dt;
	if (s <= cut) { *vx = *vy = 0.0f; return; }
	*vx = v0x * (1.0f - cut / s); *vy = v0y * (1.0f - cut / s);
}
static void legs_clear(Crowd *c, Group *G, int self, float px, float py, float f, float dt, float v0x, float v0y, float *vx, float *vy) {
	float inv = 1.0f / c->cell; int mask = c->hcap - 1;
	float hx = cosf(f) * G->half, hy = sinf(f) * G->half;
	float sp = sqrtf(*vx * *vx + *vy * *vy);
	float cnx[LC_MOST], cny[LC_MOST], cal[LC_MOST]; int nc = 0;
	int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv);
	for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
		uint32_t h = cell_hash(cx + dx, cy + dy, mask);
		for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
			const Near *n = &NB[q];
			if (n->s != G->side || n->k == self) continue;
			float mx = (n->px - n->x) / dt, my = (n->py - n->y) / dt;   /* how fast he means to go this step */
			float lim = G->half + G->rad + fabsf(n->hx) + fabsf(n->hy) + n->ra + FRIEND_GAP + (sp + sqrtf(mx * mx + my * my)) * dt;
			float ex = n->x - px, ey = n->y - py;
			if (ex * ex + ey * ey > lim * lim) continue;
			float p1x, p1y, p2x, p2y;
			seg_closest(px - hx, py - hy, px + hx, py + hy, n->x - n->hx, n->y - n->hy, n->x + n->hx, n->y + n->hy, &p1x, &p1y, &p2x, &p2y);
			float ux = p2x - p1x, uy = p2y - p1y, du = sqrtf(ux * ux + uy * uy);
			if (du < 1e-5f) continue;   /* (on top of each other: the bodies part them) */
			ux /= du; uy /= du;
			float gap = du - G->rad - n->ra - FRIEND_GAP;
			/* only his own half of the room between them: the other half is the friend's, so the two never
			 * close it, even if one stops or turns this step (found 11 Dec 2026: counting on a friend going on
			 * away, two re-forming men met when he didn't). And the room the friend opens as he goes away,
			 * less the most his legs can slow him in a step and the most the end of his body can swing
			 * round at me as he turns: that much he will open whatever he does
			 * (found 12 Dec 2026: without it, riders galloping in a line fell behind the rider before them,
			 * 458 of 500 off their places, the line 45 m deep) */
			float allow = gap > 0.0f ? 0.5f * gap / dt : 0.0f;
			float away = n->vx * ux + n->vy * uy - LEG_AMAX * dt - (c->gs[c->mg[n->k]].kind == 2 ? 1.6f : 4.0f) * sqrtf(n->hx * n->hx + n->hy * n->hy);
			if (away > 0.0f) allow += away;
			if (nc < LC_MOST) { cnx[nc] = ux; cny[nc] = uy; cal[nc] = allow; nc++; }
			else { legs_brake(v0x, v0y, dt, vx, vy); return; }   /* (more friends at hand than he can weigh: he brakes) */
		}
	}
	for (int it = 0; it < 8; it++) {
		int bad = 0;
		for (int j = 0; j < nc; j++) {
			float mine = *vx * cnx[j] + *vy * cny[j];
			if (mine > cal[j] + 1e-6f) { *vx -= (mine - cal[j]) * cnx[j]; *vy -= (mine - cal[j]) * cny[j]; bad = 1; }
		}
		if (!bad) return;
	}
	for (int j = 0; j < nc; j++) if (*vx * cnx[j] + *vy * cny[j] > cal[j] + 1e-4f) { legs_brake(v0x, v0y, dt, vx, vy); return; }
	/* (his feet give no more than they can: kept clear, he still changes speed by at most LEG_AMAX a second) */
	float ax = (*vx - v0x) / dt, ay = (*vy - v0y) / dt, al = sqrtf(ax * ax + ay * ay);
	if (al > LEG_AMAX) { *vx = v0x + ax * (LEG_AMAX / al) * dt; *vy = v0y + ay * (LEG_AMAX / al) * dt; }
}

#define ASTRAY 0.5f        /* a man this far from his place may walk into a friend */
#define ASTRAY_TURN 0.2f   /* a horse turning this far (radians) sweeps its length round */
/* Each man's step, in three parts: 0. his legs (legs), steered round friends he would walk into
 * (avoid); 1. and 2. no intent at friends (legs_clear), judged against where each friend stood and
 * how fast he means to go; twice, the second time against the others' first answers. Then he
 * moves by his speed; the bodies he touches push him back after (collide). Each part reads only
 * the part before and writes only the man's own, so the order doesn't matter. (PX, PY: where he
 * means to be at the end of the step; QX, QY, QA: scratch here, the squeeze sums start after.) */
typedef struct { Crowd *c; float dt; int phase, ntask, cap; int *tg, *ti, *tk; } MoveJob;
static void move_task(void *p, int t) {
	MoveJob *J = (MoveJob *)p;
	Crowd *c = J->c; float dt = J->dt;
	int g = J->tg[t]; Group *G = &c->gs[g];
	int i1 = J->ti[t] + TARGET_CHUNK; if (i1 > G->n) i1 = G->n;
	int rider = G->kind == 2;
	float top0 = G->speed + G->catchup;
	float turn0 = (rider ? 1.6f : 4.0f) * dt;
	for (int i = J->ti[t], k = J->tk[t]; i < i1; i++, k++) {
		/* pressed, he can't move as he would: his pace and his turn shrink with the pressure on him (3.4d, 11 Dec 2026) */
		float slow = G->pr[i] > 0.0f ? p_slow(G->kind, G->pr[i]) : 1.0f, top = top0 * slow, turn = turn0 * slow;
		float d = sqrtf((G->tx[i] - G->x[i]) * (G->tx[i] - G->x[i]) + (G->ty[i] - G->y[i]) * (G->ty[i] - G->y[i]));
		/* (only where his body can meet a friend: off his place, a horse, seeking his own way, or friends of another
		 * group near; a man at his place in a group alone is kept apart by its spacing) */
		int near = rider || man_crowded(c, G, G->x[i], G->y[i]) || G->mode == M_SURGE || G->mode == M_FLEE || G->loose || G->flow || G->reshape > 0 || d > G->speed * dt + ASTRAY;
		if (J->phase == 0) {
			float vx, vy;
			legs(c, G, i, dt, top, &vx, &vy);
			if (near && !(G->wk[i] == W_PLACE && d < ASTRAY) && vx * vx + vy * vy > TTC_MOVING * TTC_MOVING) {   /* (not a man on his place: his ranks keep him apart; found 11 Dec, a man keeping his speed builds the steering into jitter) */
				/* seeing a bump coming (3.4c): he steers round, his feet giving no more than they can */
				float wx = vx, wy = vy;
				avoid(c, G, k, G->x[i], G->y[i], G->f[i], dt, &wx, &wy);
				float ax = (wx - G->vx[i]) / dt, ay = (wy - G->vy[i]) / dt, al = sqrtf(ax * ax + ay * ay);
				if (al > LEG_AMAX) { ax *= LEG_AMAX / al; ay *= LEG_AMAX / al; }
				vx = G->vx[i] + ax * dt; vy = G->vy[i] + ay * dt;
				float s0 = sqrtf(G->vx[i] * G->vx[i] + G->vy[i] * G->vy[i]), s1 = sqrtf(vx * vx + vy * vy), lim = top > s0 ? top : s0;
				if (s1 > lim && s1 > 1e-6f) { vx *= lim / s1; vy *= lim / s1; }
			}
			c->PX[k] = G->x[i] + vx * dt; c->PY[k] = G->y[i] + vy * dt;
			continue;
		}
		float vx = (c->PX[k] - G->x[i]) / dt, vy = (c->PY[k] - G->y[i]) / dt;
		/* a rider faces the way his horse goes; a man on foot keeps facing the enemy (4.5), unless he runs; a horse shuffling a pace or two sidles, facing as he faces (12 Dec 2026: riders waiting behind their front rank turned every way) */
		float want = G->tf[i];
		float sp = sqrtf(vx * vx + vy * vy);
		if ((rider && d > 1.5f && sp > 1.5f) || (G->mode == M_FLEE && sp > 0.25f)) want = atan2f(vy, vx);
		float da0 = wrap_pi(want - G->f[i]), da = da0;
		if (da > turn) da = turn; else if (da < -turn) da = -turn;
		float nf = wrap_pi(G->f[i] + da);
		if (near) {
			/* a horse with no room to swing his length round doesn't turn (3.4c) */
			if (rider && da != 0.0f) {
				float g1 = friend_gap_at(c, G, k, G->x[i], G->y[i], nf);
				if (g1 < FRIEND_GAP && g1 < friend_gap_at(c, G, k, G->x[i], G->y[i], G->f[i])) { nf = G->f[i]; da = 0.0f; }
			}
			legs_clear(c, G, k, G->x[i], G->y[i], nf, dt, G->vx[i], G->vy[i], &vx, &vy);
		}
		if (J->phase == 1) { c->QX[k] = G->x[i] + vx * dt; c->QY[k] = G->y[i] + vy * dt; continue; }
		/* off his place, or a horse swinging round: he may meet a friend, so his group is checked */
		c->QA[k] = (d > ASTRAY || (rider && fabsf(da0) > ASTRAY_TURN)) ? 1.0f : 0.0f;
		G->ix[i] = vx; G->iy[i] = vy;
		G->x[i] += vx * dt; G->y[i] += vy * dt; G->f[i] = nf;
	}
}
static void bounds(Crowd *c);
static void move(Crowd *c, float dt) {
	if (dt <= 0.0f) return;   /* (no time goes by: nobody moves) */
	/* which groups have another of their side near (from where they stand now) */
	bounds(c);
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		G->crowded = 0;
		if (G->n == 0) continue;
		for (int h = 0; h < c->ng; h++) {
			Group *H = &c->gs[h];
			if (h == g || !H->used || H->n == 0 || H->side != G->side) continue;
			float m = TTC_RINGS * c->cell + G->half + G->rad + H->half + H->rad;
			if (G->bx0 - m < H->bx1 && H->bx0 - m < G->bx1 && G->by0 - m < H->by1 && H->by0 - m < G->by1) { if (G->crowded < 8) G->nbr[G->crowded] = h; G->crowded++; }
		}
	}
	static MoveJob J;
	J.c = c; J.dt = dt; J.ntask = 0;
	int k = 0;
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		for (int i0 = 0; i0 < G->n; i0 += TARGET_CHUNK) {
			if (J.ntask >= J.cap) {
				J.cap = J.cap ? J.cap * 2 : 256;
				J.tg = realloc(J.tg, (size_t)J.cap * sizeof(int)); J.ti = realloc(J.ti, (size_t)J.cap * sizeof(int)); J.tk = realloc(J.tk, (size_t)J.cap * sizeof(int));
			}
			J.tg[J.ntask] = g; J.ti[J.ntask] = i0; J.tk[J.ntask] = k + i0; J.ntask++;
		}
		k += G->n;
	}
	for (J.phase = 0; J.phase < 3; J.phase++) {
		int64_t tq = prof_now();
		if (J.phase == 0) near_build(c);
		par_for(J.ntask, move_task, &J);
		if (J.phase == 1) { memcpy(c->PX, c->QX, (size_t)k * sizeof(float)); memcpy(c->PY, c->QY, (size_t)k * sizeof(float)); }
		if (J.phase < 2) near_steps(c);
		prof_n[J.phase] += (double)(prof_now() - tq);
	}
	k = 0;
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		G->astray = 0;
		for (int i = 0; i < G->n; i++, k++) if (c->QA[k] != 0.0f) G->astray = 1;
	}
}

/* The bodies he touches push him back (the one law, 3.4e): every pair of bodies that overlap is
 * pushed apart, each by the other's share of their two weights (P_MASS), so the heavier gives less
 * (the position-based method games use for stiff bodies: Macklin, Mueller and Chentanez 2016); how
 * far that moves a man counts in his speed (set at the end of the step). On the last pass, count the touches.
 * The field is cut into stripes two cells wide; the men of a stripe settle their pairs with each
 * other and with the next stripe. The even stripes touch disjoint men, so they run side by side;
 * then the odd ones. (The same order every time, however many helpers there are.) */
/* A horse can't push a braced man who has a friend against him on the far side (your words, 12 Dec
 * 2026: "cavalry cannot run through formations"; decided: "a horse can't push a braced man who has a
 * friend behind him"). Braced: on foot or an archer, in a group that isn't running or loose. Worked out
 * once a step, before the bodies meet, from where each man stands: the ways a friend's body touches his
 * (within BACK_TOUCH: in the ranks nobody touches, his comrades stand a pace off), as 8 sectors. Only for groups an enemy horse group comes near. */
#define BACK_TOUCH 1.0f   /* (a friend within a pace: in the ranks they stand 0.5 m apart across, 0.85 m front to back) */
typedef struct { Crowd *c; } BackJob;
static void backing_task(void *p, int t) {
	Crowd *c = ((BackJob *)p)->c;
	int k1 = (t + 1) * COPY_CHUNK; if (k1 > c->total) k1 = c->total;
	int mask = c->hcap - 1;
	float *X = c->X, *Y = c->Y, *HX = c->HX, *HY = c->HY, *RA = c->RA;
	for (int k = t * COPY_CHUNK; k < k1; k++) {
		c->BK[k] = 0;
		Group *G = &c->gs[c->mg[k]];
		if (!G->nearhorse) continue;
		int cx = c->CX[k], cy = c->CY[k];
		for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
			uint32_t h = cell_hash(cx + dx, cy + dy, mask);
			for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
				int m = c->cell_items[q];
				if (m == k || c->S[m] != c->S[k]) continue;
				float ex = X[m] - X[k], ey = Y[m] - Y[k], lim = RA[k] + RA[m] + fabsf(HX[k]) + fabsf(HY[k]) + fabsf(HX[m]) + fabsf(HY[m]) + BACK_TOUCH;
				if (ex * ex + ey * ey > lim * lim) continue;
				float p1x, p1y, p2x, p2y;
				seg_closest(X[k] - HX[k], Y[k] - HY[k], X[k] + HX[k], Y[k] + HY[k], X[m] - HX[m], Y[m] - HY[m], X[m] + HX[m], Y[m] + HY[m], &p1x, &p1y, &p2x, &p2y);
				float nx = p2x - p1x, ny = p2y - p1y, d = sqrtf(nx * nx + ny * ny);
				if (d - RA[k] - RA[m] > BACK_TOUCH) continue;
				if (d < 1e-5f) { nx = ex; ny = ey; }
				int s = (int)floorf((atan2f(ny, nx) + 3.14159265f) * (8.0f / 6.2831853f)) & 7;
				c->BK[k] |= (uint8_t)(1u << s);
			}
		}
	}
}
static void backing(Crowd *c) {
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		G->nearhorse = 0;
		if (!G->used || G->n == 0 || G->kind == 2 || G->mode == M_FLEE || G->loose) continue;
		for (int h = 0; h < c->ng; h++) {
			Group *H = &c->gs[h];
			if (!H->used || H->n == 0 || H->kind != 2 || H->side == G->side) continue;
			float m = 5.0f;
			if (G->bx0 - m < H->bx1 && H->bx0 - m < G->bx1 && G->by0 - m < H->by1 && H->by0 - m < G->by1) { G->nearhorse = 1; break; }
		}
	}
	BackJob J = { c };
	par_for((c->total + COPY_CHUNK - 1) / COPY_CHUNK, backing_task, &J);
}
/* is man k, pushed the way (ux, uy), braced against a friend that way? (that sector or either next to it) */
static int backed(const Crowd *c, int k, float ux, float uy) {
	uint8_t b = c->BK[k];
	if (!b) return 0;
	int s = (int)floorf((atan2f(uy, ux) + 3.14159265f) * (8.0f / 6.2831853f)) & 7;
	return (b >> s & 1) || (b >> ((s + 1) & 7) & 1) || (b >> ((s + 7) & 7) & 1);
}
#define STRIPE_W 2
typedef struct { Crowd *c; int count, parity; } CollideJob;
static void collide_stripe(void *p, int t) {
	CollideJob *J = (CollideJob *)p;
	Crowd *c = J->c; int count = J->count;
	int s = c->slist[J->parity * c->nslist + t];
	int mask = c->hcap - 1;
	float *X = c->X, *Y = c->Y, *HX = c->HX, *HY = c->HY, *RA = c->RA, *W = c->W;
	int8_t *S = c->S; int *ST = c->ST;
	for (int o = c->sstart[s]; o < c->sstart[s + 1]; o++) {
		int k = c->sorder[o];
		int cx = c->CX[k], cy = c->CY[k], sk = ST[k];
		for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
			uint32_t h = cell_hash(cx + dx, cy + dy, mask);
			int q1 = c->cell_start[h + 1];
			for (int q = c->cell_start[h]; q < q1; q++) {
				int m = c->cell_items[q];
				int sm = ST[m];
				if (sm == sk ? m <= k : sm != sk + 1) continue;
				float rr = RA[k] + RA[m];
				float ex = X[m] - X[k], ey = Y[m] - Y[k];
				float hk = fabsf(HX[k]) + fabsf(HY[k]) + fabsf(HX[m]) + fabsf(HY[m]);
				float lim = rr + hk + 0.1f;
				if (ex * ex + ey * ey > lim * lim) continue;
				float nx, ny, d;
				if (hk == 0.0f) { nx = ex; ny = ey; }
				else {
					float p1x, p1y, p2x, p2y;
					seg_closest(X[k] - HX[k], Y[k] - HY[k], X[k] + HX[k], Y[k] + HY[k],
						X[m] - HX[m], Y[m] - HY[m], X[m] + HX[m], Y[m] + HY[m], &p1x, &p1y, &p2x, &p2y);
					nx = p2x - p1x; ny = p2y - p1y;
				}
				d = sqrtf(nx * nx + ny * ny);
				int wall = 0;   /* 1: k a horse against m braced and backed; 2: m a horse against k */
				if (S[k] != S[m]) {
					Group *GK = &c->gs[c->mg[k]], *GM = &c->gs[c->mg[m]];
					float ux = d > 1e-5f ? nx / d : ex, uy = d > 1e-5f ? ny / d : ey;
					if (GK->kind == 2 && GM->kind != 2 && backed(c, m, ux, uy)) { wall = 1; }
					else if (GM->kind == 2 && GK->kind != 2 && backed(c, k, -ux, -uy)) { wall = 2; }
				}
				if (count && S[k] != S[m] && d < rr + 0.08f) {
					/* touching: which edge of each is touched, and who strikes (his front on it) */
					float ux = d > 1e-5f ? nx : ex, uy = d > 1e-5f ? ny : ey;
					Group *A = &c->gs[c->mg[k]], *B = &c->gs[c->mg[m]];
					int ea = edge_of(A->f[c->mi[k]], ux, uy), eb = edge_of(B->f[c->mi[m]], -ux, -uy);
					note_touch(c, k, c->mg[m], ea == E_FRONT ? eb : -1);
					note_touch(c, m, c->mg[k], eb == E_FRONT ? ea : -1);
					/* and on the man struck: who strikes him, on which edge (each blow lands on a man) */
					if (ea == E_FRONT) { uint8_t *h = &B->hit[c->mi[m] * 3 + eb]; if (*h < 255) (*h)++; }
					if (eb == E_FRONT) { uint8_t *h = &A->hit[c->mi[k] * 3 + ea]; if (*h < 255) (*h)++; }
				}
				/* (bodies meet where they touch, friend or foe: keeping a little room from friends is the
				 * men's own want, legs_clear, 3.4e rule 4) */
				if (d >= rr) continue;
				if (d < 1e-5f) {   /* on top of each other: part them by their order */
					nx = (float)((k * 7 + m * 13) % 17) - 8.0f; ny = (float)((k * 11 + m * 5) % 19) - 9.0f;
					d = sqrtf(nx * nx + ny * ny); if (d < 1e-5f) { nx = 1; ny = 0; d = 1; }
					nx /= d; ny /= d; d = 0;
				} else { nx /= d; ny /= d; }
				float over = rr - d;
				float wa = W[m] / (W[k] + W[m]), wb = 1.0f - wa;
				if (wall == 1) { wa = 1.0f; wb = 0.0f; }   /* (a horse against a braced man backed by a friend: the horse gives all) */
				else if (wall == 2) { wa = 0.0f; wb = 1.0f; }
				X[k] -= nx * over * wa; Y[k] -= ny * over * wa;
				X[m] += nx * over * wb; Y[m] += ny * over * wb;
				/* the shoves, for squeeze (3.4d): each man's own step never comes in here */
				c->QA[k] += over * wa; c->QX[k] -= nx * over * wa; c->QY[k] -= ny * over * wa;
				c->QA[m] += over * wb; c->QX[m] += nx * over * wb; c->QY[m] += ny * over * wb;
			}
		}
	}
}

static int floor_div(int a, int b) { return a >= 0 ? a / b : -((-a + b - 1) / b); }

/* the stripes: each man's, the men of each in order, the stripes with men in them (even, then odd) */
static void stripes(Crowd *c) {
	int n = c->total;
	int x0 = 1 << 30, x1 = -(1 << 30), y0 = 1 << 30, y1 = -(1 << 30);
	for (int k = 0; k < n; k++) {
		if (c->CX[k] < x0) x0 = c->CX[k]; if (c->CX[k] > x1) x1 = c->CX[k];
		if (c->CY[k] < y0) y0 = c->CY[k]; if (c->CY[k] > y1) y1 = c->CY[k];
	}
	int along_x = (x1 - x0) >= (y1 - y0);   /* cut across the longer way */
	int lo = floor_div(along_x ? x0 : y0, STRIPE_W);
	int ns = floor_div(along_x ? x1 : y1, STRIPE_W) - lo + 1;
	if (ns + 1 > c->sncap) { c->sncap = ns + 1; c->sstart = realloc(c->sstart, (size_t)(ns + 2) * sizeof(int)); }
	if (2 * ns > c->slcap) { c->slcap = 2 * ns; c->slist = realloc(c->slist, (size_t)c->slcap * sizeof(int)); }
	memset(c->sstart, 0, (size_t)(ns + 2) * sizeof(int));
	for (int k = 0; k < n; k++) {
		int s = floor_div(along_x ? c->CX[k] : c->CY[k], STRIPE_W) - lo;
		c->ST[k] = s; c->sstart[s + 1]++;
	}
	for (int s = 0; s < ns; s++) c->sstart[s + 1] += c->sstart[s];
	static int *fill = NULL; static int fcap = 0;
	if (fcap < ns + 1) { fcap = ns + 1; fill = realloc(fill, (size_t)fcap * sizeof(int)); }
	memcpy(fill, c->sstart, (size_t)(ns + 1) * sizeof(int));
	for (int k = 0; k < n; k++) c->sorder[fill[c->ST[k]]++] = k;
	/* (slist: the even stripes with men from 0, the odd from ns) */
	c->nslist = ns;
	int ne = 0, no = 0;
	for (int s = 0; s < ns; s++) {
		if (c->sstart[s + 1] == c->sstart[s]) continue;
		if (s % 2 == 0) c->slist[ne++] = s; else c->slist[ns + no++] = s;
	}
	c->sn_even = ne; c->sn_odd = no;
}

/* No enemy passes through an enemy's ranks (your rule, 12 Dec 2026): each group's men are tied by
 * invisible lines to every man of the same group within NET_LINK, in whatever shape the group stands,
 * ranks, loose or running. No enemy body crosses a line or stands on one. Each enemy body is checked
 * against the lines near him: if the way he went this step crossed one, he is put back on the side he
 * came from (so no speed carries him through between two steps); if his body lies on one, he is moved
 * off it, to the side he came from. A man's own group's lines never hold him. Worked out from where
 * everyone stands after the bodies have met, each man's answer written apart, then all moved at once,
 * so the order doesn't matter. (Only enemies are held: the men follow their own group anyway.) */
#define NET_LINK 2.6f    /* the longest line: two men further apart than this leave a real gap (riders' ranks stand 2.4 m apart; 4 m was tried, 12 Dec 2026: more got through, not fewer) */
#define NET_MOST 24      /* enemy men a body looks at */
#define NET_REACT 16    /* line men's push-backs kept per body looked at */
typedef struct { Crowd *c; int *ri; float *rx, *ry; int *rn; int cap; } NetJob;
/* THE GRID (your words and drawing, 12 Dec 2026: "No enemy can pass through an enemy's ranks"; each
 * group's men are tied to one another by lines through their bodies, the lines adapt to whatever shape
 * it takes, even fleeing, and keep them together: "loose men are impossible"; "this grid is the
 * unbreakable law that keeps the game consistent"). Each man is tied to the man whose place is nearest
 * on his right and the man whose place is nearest behind him, as the formation's places stand now (so
 * a line, a U, a column, a wedge each bring their own grid); running or holding, the last grid is kept.
 * A tie can shorten to the bodies touching, never stretch past GRID_STRETCH times its length at the
 * places: a man pulled ahead drags his neighbours. No enemy crosses a tie (net_task). */
#define GRID_FAR 4.5f       /* m: places further apart than this are not neighbours */
#define GRID_STRETCH 2.0f   /* a tie stretches to at most twice its length at the places (estimate) */
#define GRID_LOOSE 1e9f   /* (a tie not yet taken hold) */
#define GRID_AT 1.0f      /* (a man this near his place stands at it) */      /* m: a tie longer than this (still closing up into a new shape) is no wall yet */
static void grid_build(Group *G) {
	int world = G->mode == M_WORLD && G->nw > 0;
	int np = world ? G->nw : G->nl; if (np > G->n) np = G->n;
	/* the old ties, so a tie drawn again between the same two men keeps the slack it had (found 12 Dec
	 * 2026: a U's places move every step, the grid was drawn again every step, each time with 20 cm more
	 * slack, and men walked off 20 cm a step) */
	int on = G->lset >= 0 && G->ln ? (G->lncap < G->n ? G->lncap : G->n) : 0;
	int *oln = on ? malloc((size_t)on * 4 * sizeof(int)) : 0; float *olm = on ? malloc((size_t)on * 4 * sizeof(float)) : 0;
	if (on) { memcpy(oln, G->ln, (size_t)on * 4 * sizeof(int)); memcpy(olm, G->lm, (size_t)on * 4 * sizeof(float)); }
	if (G->n > G->lncap) { int cp = G->n; G->ln = realloc(G->ln, (size_t)cp * 4 * sizeof(int)); G->lr = realloc(G->lr, (size_t)cp * 4 * sizeof(float)); G->lm = realloc(G->lm, (size_t)cp * 4 * sizeof(float)); G->lncap = cp; }
	for (int q = 0; q < G->n * 4; q++) { G->ln[q] = -1; G->lr[q] = G->lm[q] = 0.0f; }
	G->lset = 1;
	if (np < 2) { free(oln); free(olm); return; }
	const float *PX = world ? G->wx : G->lx, *PY = world ? G->wy : G->ly, *PF = world ? G->wf : G->lf;
	float x0 = PX[0], y0 = PY[0], x1 = x0, y1 = y0;
	for (int i = 1; i < np; i++) { if (PX[i] < x0) x0 = PX[i]; if (PX[i] > x1) x1 = PX[i]; if (PY[i] < y0) y0 = PY[i]; if (PY[i] > y1) y1 = PY[i]; }
	float cs = GRID_FAR; int W, H;
	for (;;) { W = (int)((x1 - x0) / cs) + 1; H = (int)((y1 - y0) / cs) + 1; if ((long long)W * H <= 8LL * np + 1024) break; cs *= 2.0f; }
	int *cnt = calloc((size_t)W * H + 1, sizeof(int)), *ord = malloc((size_t)np * sizeof(int)), *cel = malloc((size_t)np * sizeof(int));
	for (int i = 0; i < np; i++) { int cx = (int)((PX[i] - x0) / cs), cy = (int)((PY[i] - y0) / cs); cel[i] = cy * W + cx; cnt[cel[i] + 1]++; }
	for (int q = 0; q < W * H; q++) cnt[q + 1] += cnt[q];
	{ int *fill = malloc((size_t)W * H * sizeof(int)); memcpy(fill, cnt, (size_t)W * H * sizeof(int)); for (int i = 0; i < np; i++) ord[fill[cel[i]]++] = i; free(fill); }
	for (int i = 0; i < np; i++) {
		float fx, fy;
		if (world) { fx = cosf(PF[i]); fy = sinf(PF[i]); } else { fx = sinf(PF[i]); fy = -cosf(PF[i]); }   /* (his front, in the frame of the places) */
		float rx = -fy, ry = fx, bx = -fx, by = -fy;   /* his right, his back */
		int cx = cel[i] % W, cy = cel[i] / W, bR = -1, bB = -1; float dR = 1e30f, dB = 1e30f;
		for (int yy = cy - 1; yy <= cy + 1; yy++) for (int xx = cx - 1; xx <= cx + 1; xx++) {
			if (xx < 0 || yy < 0 || xx >= W || yy >= H) continue;
			for (int q = cnt[yy * W + xx]; q < cnt[yy * W + xx + 1]; q++) {
				int j = ord[q]; if (j == i) continue;
				float dx = PX[j] - PX[i], dy = PY[j] - PY[i], d2 = dx * dx + dy * dy;
				if (d2 > GRID_FAR * GRID_FAR) continue;
				float ar = dx * rx + dy * ry, ab = dx * bx + dy * by;
				if (ar > 0.05f && fabsf(ab) <= ar && d2 < dR) { dR = d2; bR = j; }
				if (ab > 0.05f && fabsf(ar) < ab && d2 < dB) { dB = d2; bB = j; }
			}
		}
		for (int s = 0; s < 2; s++) {
			int j = s == 0 ? bR : bB; if (j < 0) continue;
			float rest = sqrtf(s == 0 ? dR : dB);
			float ax = G->x[j] - G->x[i], ay = G->y[j] - G->y[i], now = sqrtf(ax * ax + ay * ay);
			/* a tie takes hold once one man stands at his place and the other is within its stretch, and from then on never
			 * lets them further apart; before that (men still walking to their places) it pulls nobody: found
			 * 12 Dec 2026, a tie that tightened as they came yanked men whose ways crossed, and riders re-forming
			 * from a column knotted into a loop, or bunched. (The net still keeps any enemy from passing between
			 * them all the while, 3.4f.) */
			float most = GRID_LOOSE; (void)now;
			if (i < on) for (int q = 0; q < 4; q++) if (oln[i * 4 + q] == j && olm[i * 4 + q] < most) most = fmaxf(GRID_STRETCH * rest, olm[i * 4 + q]);
			int a1 = i * 4 + s * 2, a2 = j * 4 + s * 2 + 1;   /* (his right is the other's left; his behind, the other's before) */
			G->ln[a1] = j; G->lr[a1] = rest; G->lm[a1] = most;
			G->ln[a2] = i; G->lr[a2] = rest; G->lm[a2] = most;
		}
	}
	free(cnt); free(ord); free(cel); free(oln); free(olm);
}
/* Breaking free in flight (your words, 15 Dec 2026: "when they flee specfically, and when they get stuck in that
 * position, the grid breaks just for them to break free, and they all run straight to best way to stick close to
 * each other and run, and then the grid comes back, snapping onto any one of them that gets close." and "only when
 * they're fleeing. not in any other situation."). Found the same day: riders who broke stood packed facing the
 * enemy, too tight to turn their horses (3.4c), and their ties held every rider behind to them: the whole group
 * crawled at under 1 m/s. So, per man and only while his group flees: stuck (going under FS_SLOW of the group's
 * pace) for FS_STUCK s, he lets go of his ties; he runs the group's way out with the rest, close together (8.6);
 * once he goes at FS_GOING of its pace he is free, and each of his ties catches again as soon as the man at its
 * other end, free too, is within its stretch. (FS_* my estimates.) */
#define FS_SLOW 0.25f
#define FS_STUCK 2.0f
#define FS_GOING 0.6f
#define FS_FREE -1.0f
static void flee_free(Group *G, float dt) {
	if (G->mode != M_FLEE || !G->fleeing) { for (int i = 0; i < G->n; i++) G->fs[i] = 0.0f; return; }   /* (only fleeing: "only when they're fleeing. not in any other situation." Falling back runs the same way, 8.6) */
	float slow = FS_SLOW * G->speed, going = FS_GOING * G->speed;
	for (int i = 0; i < G->n; i++) {
		float v2 = G->vx[i] * G->vx[i] + G->vy[i] * G->vy[i];
		if (G->fs[i] == FS_FREE) { if (v2 >= going * going) G->fs[i] = 0.0f; continue; }   /* (broken free: his ties may catch again) */
		if (v2 >= slow * slow) { G->fs[i] = 0.0f; continue; }   /* (going: not stuck) */
		G->fs[i] += dt;
		if (G->fs[i] >= FS_STUCK) {
			G->fs[i] = FS_FREE;   /* (he lets go: every tie to him, at both ends) */
			for (int s = 0; s < 4; s++) {
				int j = G->ln[i * 4 + s]; if (j < 0 || j >= G->n) continue;
				G->lm[i * 4 + s] = GRID_LOOSE;
				int back = s ^ 1;   /* (his right is the other's left; his behind, the other's before) */
				if (G->ln[j * 4 + back] == i) G->lm[j * 4 + back] = GRID_LOOSE;
			}
		}
	}
}
/* every tie held to its most, both men pulled in alike (they weigh the same) */
static void grid_hold(Crowd *c, float dt) {
	float *X = c->X, *Y = c->Y;
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used || G->k0 < 0 || !G->lset) continue;
		flee_free(G, dt);
		int flee = G->mode == M_FLEE && G->fleeing;
		for (int it = 0; it < 2; it++) for (int i = 0; i < G->n; i++) for (int s = 0; s < 4; s += 2) {
			int j = G->ln[i * 4 + s]; if (j < 0 || j >= G->n) continue;
			if (flee && (G->fs[i] == FS_FREE || G->fs[j] == FS_FREE)) continue;   /* (one of them breaking free: no tie between them) */
			int ka = G->k0 + i, kb = G->k0 + j;
			float dx = X[kb] - X[ka], dy = Y[kb] - Y[ka], d = sqrtf(dx * dx + dy * dy);
			float *most = &G->lm[i * 4 + s];
			if (it == 0 && *most >= GRID_LOOSE && d <= GRID_STRETCH * G->lr[i * 4 + s]
				&& (flee   /* (in flight it snaps on as soon as the two are within its stretch: there are no places to stand at) */
				 || (X[ka] - G->tx[i]) * (X[ka] - G->tx[i]) + (Y[ka] - G->ty[i]) * (Y[ka] - G->ty[i]) <= GRID_AT * GRID_AT
				 || (X[kb] - G->tx[j]) * (X[kb] - G->tx[j]) + (Y[kb] - G->ty[j]) * (Y[kb] - G->ty[j]) <= GRID_AT * GRID_AT)) {   /* (it takes hold once one of them stands at his place and the other has come within its stretch) */
				*most = GRID_STRETCH * G->lr[i * 4 + s];
				if (G->ln[j * 4 + s + 1] == i) G->lm[j * 4 + s + 1] = *most;
			}
			if (d > *most && d > 1e-6f) { float e = (d - *most) * 0.5f / d; X[ka] += dx * e; Y[ka] += dy * e; X[kb] -= dx * e; Y[kb] -= dy * e; }
		}
	}
}
static void net_task(void *p, int t) {
	Crowd *c = ((NetJob *)p)->c;
	int k1 = (t + 1) * COPY_CHUNK; if (k1 > c->total) k1 = c->total;
	int mask = c->hcap - 1;
	float *X = c->X, *Y = c->Y, *HX = c->HX, *HY = c->HY, *RA = c->RA;
	for (int k = t * COPY_CHUNK; k < k1; k++) {
		Group *G = &c->gs[c->mg[k]]; int i = c->mi[k];
		float px = X[k], py = Y[k], ox = G->ox[i], oy = G->oy[i];
		float mv = sqrtf((px - ox) * (px - ox) + (py - oy) * (py - oy));
		float reach = NET_LINK + RA[k] + fabsf(HX[k]) + fabsf(HY[k]) + mv + 1.0f;
		int nb[NET_MOST], nn = 0, rings = (int)ceilf(reach / c->cell);
		for (int dy = -rings; dy <= rings && nn < NET_MOST; dy++) for (int dx = -rings; dx <= rings && nn < NET_MOST; dx++) {
			uint32_t h = cell_hash(c->CX[k] + dx, c->CY[k] + dy, mask);
			for (int q = c->cell_start[h]; q < c->cell_start[h + 1] && nn < NET_MOST; q++) {
				int m = c->cell_items[q];
				if (c->S[m] == c->S[k]) continue;
				float ex = X[m] - px, ey = Y[m] - py;
				if (ex * ex + ey * ey <= reach * reach) nb[nn++] = m;
			}
		}
		float nx0 = px, ny0 = py, mx0 = 0.0f, my0 = 0.0f;   /* (nx0: where the lines put him; mx0: how far he really moves) */
		NetJob *NJ = (NetJob *)p; int *rn = &NJ->rn[t]; int base = t * NJ->cap;
		if (nn >= 1) {
			for (int it = 0; it < 2; it++) for (int u = 0; u < nn; u++) for (int s = 0; s < 4; s++) {
				/* the ties of the enemy men near him: the grid's lines */
				int a = nb[u]; const Group *GL = &c->gs[c->mg[a]]; int ia = c->mi[a];
				if (GL->k0 < 0 || !GL->lset || ia >= GL->n) continue;
				int jb = GL->ln[ia * 4 + s]; if (jb < 0 || jb >= GL->n) continue;
				int b = GL->k0 + jb;
				float ax = X[a], ay = Y[a], bx = X[b], by = Y[b];
				float lx = bx - ax, ly = by - ay, ll = lx * lx + ly * ly;
				float lmost = fminf(GL->lm[ia * 4 + s] + 0.05f, GRID_WALL);
				if (ll > lmost * lmost || ll < 1e-6f) continue;
				float L = sqrtf(ll), nx = -ly / L, ny = lx / L;   /* the line's normal */
				/* which side he came from: his old place against the line where it was then (found 12 Dec
				 * 2026: against the line where it is now, a line that stepped past a man standing in its gap
				 * had him "come from" behind it, and put him into its ranks) */
				const Group *GA = &c->gs[c->mg[a]], *GB = &c->gs[c->mg[b]];
				float oax = GA->ox[c->mi[a]], oay = GA->oy[c->mi[a]], obx = GB->ox[c->mi[b]], oby = GB->oy[c->mi[b]];
				float olx = obx - oax, oly = oby - oay, oll = sqrtf(olx * olx + oly * oly);
				if (oll < 1e-3f) continue;
				float so = ((ox - oax) * -oly + (oy - oay) * olx) / oll;
				if (fabsf(so) < 1e-4f) continue;                  /* (he started on it: no side to keep) */
				float sg = so > 0.0f ? 1.0f : -1.0f;
				/* his body: the nearest point of it to the line */
				float p1x, p1y, p2x, p2y;
				seg_closest(nx0 - HX[k], ny0 - HY[k], nx0 + HX[k], ny0 + HY[k], ax, ay, bx, by, &p1x, &p1y, &p2x, &p2y);
				float sp = (nx0 - ax) * nx + (ny0 - ay) * ny;     /* where his centre is now */
				float along = ((nx0 - ax) * lx + (ny0 - ay) * ly) / ll;
				/* (a man can only have crossed a line he was within reach of: as far as he and the line moved
				 * this step, plus his body. Found 12 Dec 2026: a line that turned had men metres off it
				 * "come from" its other side, and they were flung across the field) */
				float lmv = fmaxf(sqrtf((ax - oax) * (ax - oax) + (ay - oay) * (ay - oay)), sqrtf((bx - obx) * (bx - obx) + (by - oby) * (by - oby)));
				float oalong = ((ox - oax) * olx + (oy - oay) * oly) / (oll * oll);
				int crossed = sp * sg < 0.0f && along > -0.05f && along < 1.05f && oalong > -0.05f && oalong < 1.05f
					&& fabsf(sp) + fabsf(so) <= mv + lmv + RA[k] + fabsf(HX[k] * nx + HY[k] * ny) + 0.05f;
				float gx = p1x - p2x, gy = p1y - p2y, gd = sqrtf(gx * gx + gy * gy);
				int on = gd < RA[k] && ((p2x - ax) * lx + (p2y - ay) * ly) > 0.0f && ((p2x - bx) * lx + (p2y - by) * ly) < 0.0f;
				if (!crossed && !on) continue;
				{   /* the net keeps him out of their ranks, never in them: he came from the inside if as many of
					 * that group's men near him stand on the side he came from as on the other (found 12 Dec
					 * 2026: a group's wings wheeling round men of ours drew their lines round them, and the
					 * net then held them there; at a front rank, all of its men are on the far side) */
					int same = 0, other = 0;
					for (int w = 0; w < nn; w++) {
						int m = nb[w];
						if (m == a || m == b || c->mg[m] != c->mg[a]) continue;
						if (((X[m] - ax) * nx + (Y[m] - ay) * ny) * sg > 0.0f) same++; else other++;
					}
					if (same > 0 && same >= other) continue;
				}
				/* back to his own side, his body just clear of the line */
				float want = RA[k] + fabsf(HX[k] * nx + HY[k] * ny) + 0.01f;
				float push = sg * want - sp;
				if (push * sg > 0.0f) {
					/* shared by weight, as men bump (P_MASS): he moves his share, the two men of the line the rest,
					 * each by how near he is to him (found 12 Dec 2026: with all of it on him, a line walking up
					 * shoved men before it like a plough, and felt nothing). A horse never pushes a foot line
					 * apart (your words, 12 Dec 2026: a horse can't push a braced man): against him it holds. */
					float wl = 0.5f * (c->W[a] + c->W[b]);
					float sk = (c->gs[c->mg[k]].kind == 2 && c->gs[c->mg[a]].kind != 2) ? 1.0f : wl / (c->W[k] + wl);
					float tt = along < 0.0f ? 0.0f : (along > 1.0f ? 1.0f : along);
					nx0 += nx * push; ny0 += ny * push;
					mx0 += nx * push * sk; my0 += ny * push * sk;
					if (sk < 1.0f && *rn + 2 <= NJ->cap) {
						float r = -push * (1.0f - sk);
						NJ->ri[base + *rn] = a; NJ->rx[base + *rn] = nx * r * (1.0f - tt); NJ->ry[base + *rn] = ny * r * (1.0f - tt); (*rn)++;
						NJ->ri[base + *rn] = b; NJ->rx[base + *rn] = nx * r * tt; NJ->ry[base + *rn] = ny * r * tt; (*rn)++;
					}
				}
			}
		}
		c->DX[k] = mx0; c->DY[k] = my0;   /* (scratch: pressure writes its own after) */
	}
}
static void net(Crowd *c) {
	static int *ri = 0, *rn = 0; static float *rx = 0, *ry = 0; static int have = 0;
	int nt = (c->total + COPY_CHUNK - 1) / COPY_CHUNK, cap = COPY_CHUNK * NET_REACT;
	if (nt > have) { ri = realloc(ri, (size_t)nt * cap * sizeof(int)); rx = realloc(rx, (size_t)nt * cap * sizeof(float)); ry = realloc(ry, (size_t)nt * cap * sizeof(float)); rn = realloc(rn, (size_t)nt * sizeof(int)); have = nt; }
	for (int t = 0; t < nt; t++) rn[t] = 0;
	NetJob J = { c, ri, rx, ry, rn, cap };
	par_for(nt, net_task, &J);
	for (int k = 0; k < c->total; k++) { c->X[k] += c->DX[k]; c->Y[k] += c->DY[k]; }
	for (int t = 0; t < nt; t++) for (int r = 0; r < rn[t]; r++) { int m = ri[t * cap + r]; c->X[m] += rx[t * cap + r]; c->Y[m] += ry[t * cap + r]; }   /* (in order: the same battle whatever the helpers) */
}
static void collide(Crowd *c, int count) {
	CollideJob J = { c, count, 0 };
	par_for(c->sn_even, collide_stripe, &J);
	J.parity = 1;
	par_for(c->sn_odd, collide_stripe, &J);
}

static void bounds(Crowd *c) {
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used || G->n == 0) continue;
		G->bx0 = G->bx1 = G->x[0]; G->by0 = G->by1 = G->y[0];
		for (int i = 1; i < G->n; i++) {
			if (G->x[i] < G->bx0) G->bx0 = G->x[i]; if (G->x[i] > G->bx1) G->bx1 = G->x[i];
			if (G->y[i] < G->by0) G->by0 = G->y[i]; if (G->y[i] > G->by1) G->by1 = G->y[i];
		}
	}
}

/* the men on the field (only = 1: only those of active groups) as the flat list */
static void list_men(Crowd *c, int only) {
	int total = 0;
	float big = 0.5f;
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used || (only && !G->active)) continue;
		total += G->n;
		float r = 2.0f * (G->half + G->rad);
		if (r > big) big = r;
	}
	c->total = total;
	c->cell = big;
	if (total > c->cap) {
		int cp = c->cap ? c->cap : 1024; while (cp < total) cp *= 2;
		c->mg = realloc(c->mg, (size_t)cp * sizeof(int)); c->mi = realloc(c->mi, (size_t)cp * sizeof(int));
		c->slot_g = realloc(c->slot_g, (size_t)cp * 2 * sizeof(int)); c->slot_e = realloc(c->slot_e, (size_t)cp * 2);
		c->X = realloc(c->X, cp * sizeof(float)); c->Y = realloc(c->Y, cp * sizeof(float));
		c->HX = realloc(c->HX, cp * sizeof(float)); c->HY = realloc(c->HY, cp * sizeof(float));
		c->RA = realloc(c->RA, cp * sizeof(float)); c->W = realloc(c->W, cp * sizeof(float)); c->S = realloc(c->S, cp);
		c->TK = realloc(c->TK, cp); c->BK = realloc(c->BK, cp); c->NP = realloc(c->NP, cp * sizeof(int));
		c->TKD = realloc(c->TKD, cp * sizeof(float));
		c->CX = realloc(c->CX, cp * sizeof(int)); c->CY = realloc(c->CY, cp * sizeof(int));
		c->ST = realloc(c->ST, cp * sizeof(int)); c->sorder = realloc(c->sorder, cp * sizeof(int));
		c->QA = realloc(c->QA, cp * sizeof(float)); c->QX = realloc(c->QX, cp * sizeof(float)); c->QY = realloc(c->QY, cp * sizeof(float));
		c->VX = realloc(c->VX, cp * sizeof(float)); c->VY = realloc(c->VY, cp * sizeof(float));
		c->PX = realloc(c->PX, cp * sizeof(float)); c->PY = realloc(c->PY, cp * sizeof(float));
		c->CN = realloc(c->CN, (size_t)cp * P_MAXC * sizeof(int)); c->CNN = realloc(c->CNN, cp);
		c->CNX = realloc(c->CNX, (size_t)cp * P_MAXC * sizeof(float)); c->CNY = realloc(c->CNY, (size_t)cp * P_MAXC * sizeof(float));
		c->DX = realloc(c->DX, cp * sizeof(float)); c->DY = realloc(c->DY, cp * sizeof(float));
		c->LX = realloc(c->LX, cp * sizeof(float)); c->LY = realloc(c->LY, cp * sizeof(float));
		c->AH = realloc(c->AH, cp);
		c->HL = realloc(c->HL, cp * sizeof(int));
		c->LX2 = realloc(c->LX2, cp * sizeof(float)); c->LY2 = realloc(c->LY2, cp * sizeof(float)); c->LS = realloc(c->LS, cp * sizeof(float));
		c->cap = cp;
	}
	int k = 0;
	for (int g = 0; g < c->ng; g++) c->gs[g].k0 = -1;
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used || (only && !G->active)) continue;
		G->k0 = k;
		for (int i = 0; i < G->n; i++) { c->mg[k] = g; c->mi[k] = i; k++; }
	}
}

/* (tests only, CROWD_DIAG set: riders of one side sitting more than 10 cm inside each other,
 * counted at three moments of each step, into prof_n[3..5]) */
static int diag_on = -1;
static void diag_count(Crowd *c, int slot) {
	list_men(c, 0); gather(c); build_hash(c);
	float inv = 1.0f / c->cell; int mask = c->hcap - 1; double n = 0.0;
	for (int k = 0; k < c->total; k++) {
		if (c->gs[c->mg[k]].kind != 2) continue;
		int cx = (int)floorf(c->X[k] * inv), cy = (int)floorf(c->Y[k] * inv);
		for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
			uint32_t h = cell_hash(cx + dx, cy + dy, mask);
			for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
				int j = c->cell_items[q];
				if (j <= k || c->S[j] != c->S[k] || c->gs[c->mg[j]].kind != 2) continue;
				float p1x, p1y, p2x, p2y;
				seg_closest(c->X[k] - c->HX[k], c->Y[k] - c->HY[k], c->X[k] + c->HX[k], c->Y[k] + c->HY[k], c->X[j] - c->HX[j], c->Y[j] - c->HY[j], c->X[j] + c->HX[j], c->Y[j] + c->HY[j], &p1x, &p1y, &p2x, &p2y);
				float d = sqrtf((p1x - p2x) * (p1x - p2x) + (p1y - p2y) * (p1y - p2y));
				if (d < c->RA[k] + c->RA[j] - 0.1f) { n += 1.0; if (slot == 5 && (!c->gs[c->mg[k]].active || !c->gs[c->mg[j]].active)) prof_n[6] += 1.0; if (slot == 5 && c->mg[k] == c->mg[j]) prof_n[7] += 1.0; }
			}
		}
	}
	prof_n[slot] += n;
}

/* ------------------------------------------------------------------ pressure (3.4d) */
/* Pressure as real men feel it (your words, 11 Dec 2026: "Think like they are real men and apply
 * pressure law through real math and physics"). A man pushes with his own legs only when he can't
 * go where he means to: his mass times the speed he wants less the speed he has, over half a
 * second (Helbing, Farkas & Vicsek, Nature 2000), never more than his feet can give (Fruin: about
 * 690 N a man pushing in a panic). The force goes on through the bodies he touches, those most
 * straight ahead of it taking the most, man to man, adding up as it goes (Fruin: three men
 * pushing together 1,370 N, five 3,430 N); a man with nobody ahead of it gives way instead. The
 * pressure on a man is the part of the forces on him that cancel: pushed from behind and held in
 * front, or pressed from both sides. Shoved from one side with room to give way, he has none; his
 * own push never counts against him (3.4d, 8 Dec). Same law for every man, both sides. */
#define P_TAU 0.5f
#define P_MU 0.7f
#define P_PASSES 3
#define P_MOST 60000.0f   /* (a bound on a man's force, against rounding running away) */
/* what a body bears, by its weight (decided 11 Dec 2026: "by weight"): half his speed at P_HALF a
 * man of 100 kg (men pressed on a bar: 623 N), crushing from P_CRUSH (1,100 N); both scaled by weight */
#define P_HALF 623.0f
#define P_CRUSH 1100.0f
#define P_BREATH 300.0f   /* (s of breath a man can lose: then he is dead) */
#define P_DEAD 1e9f       /* (crushed to death: he falls when the blows are next dealt) */
static float p_slow(int kind, float p) { float M = P_MASS[kind < 0 || kind > 2 ? 0 : kind]; return 1.0f / (1.0f + p / (P_HALF * M / 100.0f)); }
static float p_crush(int kind, float p) {
	/* how fast a man loses his breath under pressure p (seconds lost a second): over his crush mark
	 * (P_CRUSH, by weight) he can't breathe, the harder pressed the faster: at the mark he lasts
	 * P_BREATH (5 minutes), at twice it 1 1/2 minutes, at three times 45 s */
	float mark = P_CRUSH * P_MASS[kind < 0 || kind > 2 ? 0 : kind] / 100.0f;
	return p > mark ? powf(p / mark, 1.73f) : 0.0f;
}
#define P_CHUNK 1024
typedef struct { Crowd *c; float dt; int pass; } PJob;

/* who each man touches, his own push, and his force from last step to start from */
static void p_begin(void *p, int t) {
	PJob *J = (PJob *)p; Crowd *c = J->c; float dt = J->dt;
	int mask = c->hcap - 1;
	int k1 = (t + 1) * P_CHUNK; if (k1 > c->total) k1 = c->total;
	float *X = c->X, *Y = c->Y, *HX = c->HX, *HY = c->HY, *RA = c->RA;
	for (int k = t * P_CHUNK; k < k1; k++) {
		int n = 0, held = 0;
		for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
			uint32_t h = cell_hash(c->CX[k] + dx, c->CY[k] + dy, mask);
			for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
				int m = c->cell_items[q];
				if (m == k || n >= P_MAXC) continue;
				float rr = RA[k] + RA[m] + (c->S[k] == c->S[m] ? FRIEND_GAP : 0.0f);
				float ex = X[m] - X[k], ey = Y[m] - Y[k];
				float hk = fabsf(HX[k]) + fabsf(HY[k]) + fabsf(HX[m]) + fabsf(HY[m]);
				float lim = rr + hk + 0.1f;
				if (ex * ex + ey * ey > lim * lim) continue;
				float nx = ex, ny = ey;
				if (hk != 0.0f) {
					float p1x, p1y, p2x, p2y;
					seg_closest(X[k] - HX[k], Y[k] - HY[k], X[k] + HX[k], Y[k] + HY[k],
						X[m] - HX[m], Y[m] - HY[m], X[m] + HX[m], Y[m] + HY[m], &p1x, &p1y, &p2x, &p2y);
					nx = p2x - p1x; ny = p2y - p1y;
				}
				float d = sqrtf(nx * nx + ny * ny);
				if (d >= rr + 0.02f) continue;
				if (d < 1e-5f) { nx = ex; ny = ey; d = sqrtf(nx * nx + ny * ny); if (d < 1e-5f) continue; }
				if (c->S[k] != c->S[m]) held = 1;
				c->CN[k * P_MAXC + n] = m; c->CNX[k * P_MAXC + n] = nx / d; c->CNY[k * P_MAXC + n] = ny / d; n++;
			}
		}
		c->CNN[k] = (uint8_t)n;
		c->AH[k] = (uint8_t)held;
		Group *G = &c->gs[c->mg[k]]; int i = c->mi[k];
		float dxp = 0.0f, dyp = 0.0f;
		if (n > 0) {
			float vx = (X[k] - G->ox[i]) / dt, vy = (Y[k] - G->oy[i]) / dt;
			/* (the speed his legs meant him to go this step against the speed he got: 3.4e, the law's own want;
			 * before it, the whole way to his want at his pace, which the law's legs never ask in one step) */
			float ux = G->ix[i], uy = G->iy[i];
			float M = P_MASS[G->kind < 0 || G->kind > 2 ? 0 : G->kind];
			dxp = M * (ux - vx) / P_TAU; dyp = M * (uy - vy) / P_TAU;
			float dl = sqrtf(dxp * dxp + dyp * dyp), most = P_MU * M * 9.81f;
			if (dl > most) { dxp *= most / dl; dyp *= most / dl; }
		}
		c->DX[k] = dxp; c->DY[k] = dyp;
		c->LX[k] = n > 0 ? G->pfx[i] : 0.0f; c->LY[k] = n > 0 ? G->pfy[i] : 0.0f;
	}
}

/* who is held by the enemy (your rule, 11 Dec 2026: pressure happens "when enemies act on each
 * other. Not on allies"): a man touching an enemy, and every man touching one who is, on through
 * the crowd. Friends with no enemy at the end of them only jostle: no pressure. (Sweeps back and
 * forth over the men, each taking what his neighbours have so far, till nothing changes.) */
static void p_hold(Crowd *c) {
	for (int sweep = 0; sweep < 64; sweep++) {
		int changed = 0, fwd = (sweep & 1) == 0;
		for (int q = 0; q < c->total; q++) {
			int k = fwd ? q : c->total - 1 - q;
			if (c->AH[k]) continue;
			for (int j = 0; j < c->CNN[k]; j++) if (c->AH[c->CN[k * P_MAXC + j]]) { c->AH[k] = 1; changed = 1; break; }
		}
		if (!changed) break;
	}
}

/* how much of each man's force the men ahead of it take between them */
static void p_share(void *p, int t) {
	PJob *J = (PJob *)p; Crowd *c = J->c;
	int q1 = (t + 1) * P_CHUNK; if (q1 > c->nhl) q1 = c->nhl;   /* (only the men the enemy holds: no one else carries force) */
	for (int q = t * P_CHUNK; q < q1; q++) { int k = c->HL[q];
		float lx = c->LX[k], ly = c->LY[k], l = sqrtf(lx * lx + ly * ly), s = 0.0f;
		if (l > 1e-3f) for (int j = 0; j < c->CNN[k]; j++) {
			if (!c->AH[c->CN[k * P_MAXC + j]]) continue;   /* (nobody the enemy holds: he gives way) */
			float a = (c->CNX[k * P_MAXC + j] * lx + c->CNY[k * P_MAXC + j] * ly) / l;
			if (a > 0.0f) s += a;
		}
		c->LS[k] = s;
	}
}

/* what comes to man k from the men he touches: each passes on his force, shared among the men
 * ahead of it by how straight ahead they are */
static float p_from(Crowd *c, int k, int j, float *tx, float *ty) {
	int m = c->CN[k * P_MAXC + j];
	float nx = -c->CNX[k * P_MAXC + j], ny = -c->CNY[k * P_MAXC + j];   /* from m to k */
	*tx = *ty = 0.0f;
	if (!c->AH[m]) return 0.0f;   /* (a man the enemy holds nobody behind: his own push alone, which no one takes; found 12 Dec 2026, his share and force were read where they were never set, and the same battle came out differently) */
	float lx = c->LX[m], ly = c->LY[m], l = sqrtf(lx * lx + ly * ly);
	if (l < 1e-3f || c->LS[m] < 1e-6f) return 0.0f;
	if (!c->AH[k]) return 0.0f;   /* (the enemy holds nobody behind him: nothing comes to him) */
	float a = (nx * lx + ny * ly) / l;
	if (a <= 0.0f) return 0.0f;
	float f = l * a / c->LS[m];
	*tx = nx * f; *ty = ny * f;
	return f;
}
static void p_pass(void *p, int t) {
	PJob *J = (PJob *)p; Crowd *c = J->c;
	int q1 = (t + 1) * P_CHUNK; if (q1 > c->nhl) q1 = c->nhl;   /* (only the men the enemy holds: no one else carries force) */
	for (int q = t * P_CHUNK; q < q1; q++) { int k = c->HL[q];
		float x = c->DX[k], y = c->DY[k], tx, ty;
		for (int j = 0; j < c->CNN[k]; j++) { p_from(c, k, j, &tx, &ty); x += tx; y += ty; }
		float l = sqrtf(x * x + y * y);
		if (l > P_MOST) { x *= P_MOST / l; y *= P_MOST / l; }
		c->LX2[k] = x; c->LY2[k] = y;
	}
}

/* the pressure on each man: the forces on him that cancel (what comes to him, and the men he
 * pushes pushing back), half of all of them added up less what they come to together */
static void p_end(void *p, int t) {
	PJob *J = (PJob *)p; Crowd *c = J->c;
	int q1 = (t + 1) * P_CHUNK; if (q1 > c->nhl) q1 = c->nhl;   /* (only the men the enemy holds: no one else carries force) */
	for (int q = t * P_CHUNK; q < q1; q++) { int k = c->HL[q];
		Group *G = &c->gs[c->mg[k]]; int i = c->mi[k];
		float sum = 0.0f, vx = 0.0f, vy = 0.0f, tx, ty;
		float lx = c->LX[k], ly = c->LY[k], l = sqrtf(lx * lx + ly * ly);
		for (int j = 0; j < c->CNN[k]; j++) {
			sum += p_from(c, k, j, &tx, &ty); vx += tx; vy += ty;   /* the man he touches pushing him */
			if (l > 1e-3f && c->LS[k] > 1e-6f && c->AH[c->CN[k * P_MAXC + j]]) {   /* he pushing that man: who pushes back as hard */
				float a = (c->CNX[k * P_MAXC + j] * lx + c->CNY[k * P_MAXC + j] * ly) / l;
				if (a > 0.0f) {
					float f = l * a / c->LS[k];
					sum += f; vx -= c->CNX[k * P_MAXC + j] * f; vy -= c->CNY[k * P_MAXC + j] * f;
				}
			}
		}
		float pr = 0.5f * (sum - sqrtf(vx * vx + vy * vy));
		G->pr[i] = pr > 0.0f ? pr : 0.0f;
		G->pfx[i] = lx; G->pfy[i] = ly;
	}
}

/* each man's own count (your words, 11 Dec 2026: "it must track the pressure each man is feeling.
 * If a man's pressure reaches a certain extent. HE dies."): over his crush mark he loses breath,
 * faster the harder he is pressed; free of it he gets it back, a second a second; when he has
 * lost P_BREATH he is dead. And the group's part: for each edge, how much worse the blows on its
 * struck men fall (a man pressed half way to stopping is half way to struck from behind) */
static void p_sum(Crowd *c, float dt) {
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		float hv[3] = { 0, 0, 0 }, hn[3] = { 0, 0, 0 }, most = 0.0f; int over = 0, dead = 0;
		for (int i = 0; i < G->n; i++) {
			float p = G->pr[i];
			for (int e = 0; e < 3; e++) hn[e] += G->hit[i * 3 + e];
			if (G->cd[i] < P_DEAD) {
				float h = p_crush(G->kind, p);
				if (h > 0.0f) { G->cd[i] += h * dt; over++; }
				else if (G->cd[i] > 0.0f) G->cd[i] = G->cd[i] > dt ? G->cd[i] - dt : 0.0f;
				if (G->cd[i] >= P_BREATH) { G->cd[i] = P_DEAD; dead++; }
			}
			if (p <= 0.0f) continue;
			float v = 1.0f - p_slow(G->kind, p);
			for (int e = 0; e < 3; e++) hv[e] += G->hit[i * 3 + e] * v;
			if (p > most) most = p;
		}
		for (int e = 0; e < 3; e++) G->vul[e] = hn[e] > 0.0f ? hv[e] / hn[e] : 0.0f;
		G->crushed += dead; G->pmost = most; G->nover = over;
	}
}

static void pressure(Crowd *c, float dt) {
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (G->used && !G->active && G->n > 0) { memset(G->pr, 0, (size_t)G->n * sizeof(float)); memset(G->pfx, 0, (size_t)G->n * sizeof(float)); memset(G->pfy, 0, (size_t)G->n * sizeof(float)); }
	}
	if (c->total <= 0 || dt <= 0.0f) { p_sum(c, dt); return; }
	PJob J = { c, dt, 0 };
	int nt = (c->total + P_CHUNK - 1) / P_CHUNK;
	int64_t z0 = prof_now();
	par_for(nt, p_begin, &J);
	int64_t z1 = prof_now();
	p_hold(c);
	c->nhl = 0;
	for (int k = 0; k < c->total; k++) {
		if (c->AH[k]) c->HL[c->nhl++] = k;
		else {   /* held by no enemy: no pressure; what he passes on is his own push alone, which no one takes */
			Group *G = &c->gs[c->mg[k]]; int i = c->mi[k];
			G->pr[i] = 0.0f; G->pfx[i] = c->DX[k]; G->pfy[i] = c->DY[k];
		}
	}
	int nh = (c->nhl + P_CHUNK - 1) / P_CHUNK;
	int64_t z2 = prof_now();
	prof_t[8] += (double)(z1 - z0); prof_t[9] += (double)(z2 - z1);
	for (int pass = 0; pass < P_PASSES; pass++) {
		par_for(nh, p_share, &J);
		par_for(nh, p_pass, &J);
		float *t1 = c->LX; c->LX = c->LX2; c->LX2 = t1;
		float *t2 = c->LY; c->LY = c->LY2; c->LY2 = t2;
	}
	par_for(nh, p_share, &J);
	par_for(nh, p_end, &J);
	int64_t z3 = prof_now();
	p_sum(c, dt);
	prof_t[10] += (double)(z3 - z2); prof_t[11] += (double)(prof_now() - z3);
}

static void step(Crowd *c, float dt) {
	int64_t pa = prof_now();
	int seek = 0;
	for (int g = 0; g < c->ng; g++) if (c->gs[g].used && (c->gs[g].mode == M_SURGE || c->gs[g].mode == M_FLEE || c->gs[g].press != 0.0f || c->gs[g].stepup || c->gs[g].flow || c->gs[g].loose)) seek = 1;
	/* where each man stands as the step starts (his speed at its end is how far he went, 3.4e) */
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		for (int i = 0; i < G->n; i++) { G->ox[i] = G->x[i]; G->oy[i] = G->y[i]; }
	}
	(void)seek;
	int64_t s1 = prof_now();
	list_men(c, 0);
	int64_t s2 = prof_now();
	gather(c); build_hash(c);   /* (where they stood: for the nearest enemy, running clear and seeing a bump coming) */
	backing(c);   /* (who is braced, numbered as now: a rider goes for no braced man; found 12 Dec 2026, it was read as numbered for the last step's collisions, the wrong men or none, and the same battle came out differently) */
	if (diag_on < 0) diag_on = getenv("CROWD_DIAG") != NULL;
	if (diag_on) diag_count(c, 3);
	int64_t p0 = prof_now();
	mark_taken(c);
	prof_t[3] += (double)(p0 - pa);
	int64_t fm0 = prof_now();
	for (int g = 0; g < c->ng; g++) {   /* the maps of the way out, drawn again as the enemy moves (8.6) */
		Group *G = &c->gs[g];
		if (G->used && G->mode == M_FLEE && G->goal && (!G->fd || c->time - G->fage >= F_EVERY)) flee_map(c, G);
	}
	prof_t[7] += (double)(prof_now() - fm0);
	targets(c, dt);
	int64_t p1 = prof_now();
	move(c, dt);
	if (diag_on) diag_count(c, 4);
	bounds(c);
	/* Only bodies that can touch another are checked: groups whose ground comes within a
	 * metre of another group's, and men surging, running or riding to new places. A group
	 * standing or marching alone, every man at his place, keeps its men apart by its own spacing;
	 * a man off his place, or a horse turning, can walk into a friend, so his group is checked. */
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (G->used) G->active = G->mode == M_SURGE || G->mode == M_FLEE || G->mode == M_WORLD || G->astray;
	}
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used || G->n == 0) continue;
		for (int h = g + 1; h < c->ng; h++) {
			Group *H = &c->gs[h];
			if (!H->used || H->n == 0) continue;
			float m = 1.0f + G->half + G->rad + H->half + H->rad;
			if (G->bx0 - m < H->bx1 && H->bx0 - m < G->bx1 && G->by0 - m < H->by1 && H->by0 - m < G->by1) G->active = H->active = 1;
		}
	}
	for (int g = 0; g < c->ng; g++) { Group *G = &c->gs[g]; if (G->used && G->n > 0) { memset(G->hit, 0, (size_t)G->n * 3); memset(G->sq, 0, (size_t)G->n * sizeof(float)); } }
	int64_t pb = prof_now();
	for (int g = 0; g < c->ng; g++) { Group *G = &c->gs[g]; if (G->used && G->n > 0 && (!G->lset || G->lncap < G->n)) grid_build(G); }
	list_men(c, 1);
	for (int t = 0; t < c->total * 2; t++) { c->slot_g[t] = -1; c->slot_e[t] = -1; }
	c->nrec = 0;
	if (c->total > 0) {
		gather(c);
		build_hash(c);
		int64_t p2 = prof_now();
		prof_t[4] += (double)(p2 - pb);
		stripes(c);
		backing(c);
		memset(c->QA, 0, (size_t)c->total * sizeof(float)); memset(c->QX, 0, (size_t)c->total * sizeof(float)); memset(c->QY, 0, (size_t)c->total * sizeof(float));
		for (int pass = 0; pass < 2; pass++) collide(c, pass == 1);
		grid_hold(c, dt);
		net(c);
		prof_t[1] += (double)(prof_now() - p2);
		int64_t p3 = prof_now();
		scatter(c);
		bounds(c);
		{ int64_t q0 = prof_now(); pressure(c, dt); prof_t[6] += (double)(prof_now() - q0); }
	} else pressure(c, dt);   /* (nobody touching anybody: every pressure is 0) */
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		if (G->captfoe < G->n) { G->captfoe = G->n; G->tfoe = realloc(G->tfoe, (size_t)G->n * sizeof(int)); }
		for (int i = 0; i < G->n; i++) G->tfoe[i] = -1;
	}
	/* the touches, per group and enemy group */
	for (int m = 0; m < c->total; m++) {
		for (int s = 0; s < 2; s++) {
			int foe = c->slot_g[m * 2 + s];
			if (foe < 0) continue;
			int e = c->slot_e[m * 2 + s];
			rec_of(c, c->mg[m], foe)->touched++;         /* his group touches foe */
			{ Group *M = &c->gs[c->mg[m]]; int i = c->mi[m]; if (M->tfoe && i < M->captfoe && M->tfoe[i] < 0) M->tfoe[i] = foe; }
			if (e >= 0) rec_of(c, foe, c->mg[m])->a[e]++; /* and strikes it on edge e */
		}
	}
	/* his speed: how far he went this step, his legs and the shoves together (3.4e) */
	if (dt > 0.0f) for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		for (int i = 0; i < G->n; i++) { G->vx[i] = (G->x[i] - G->ox[i]) / dt; G->vy[i] = (G->y[i] - G->oy[i]) / dt; }
		if (G->reshape > 0) G->reshape--;
	}
	if (diag_on) diag_count(c, 5);
	prof_t[0] += (double)(p1 - p0);
	prof_t[5] += (double)(pb - p1);
	prof_t[2] += (double)(prof_now() - p0);
	c->time += dt;
}

/* ------------------------------------------------------------------ the methods */
typedef struct { double f[12]; int64_t i[12]; const float *a; int64_t an; } Args;
/* keep_clear(points [x, y per rider, float], files): the riders of a banded line nudged apart till no two
 * horses stand closer than BAND_CLEAR (rules.gd _keep_clear, the same steps in the same order). Worked
 * out exactly as GDScript does it (its Vector2 in float, its numbers in double), so the places are the
 * same to the last bit: a speed-up only (Game Design 3.6). Precise maths here, whatever the rest is built with. */
#pragma float_control(precise, on, push)
#pragma fp_contract(off)
static void m_keep_clear(Crowd *c, Args *a, void *r) {
	(void)c;
	int64_t n = a->an / 2;
	int64_t files = a->i[1];
	float *o = pfa_out(r, n * 2);
	if (!o) return;
	for (int64_t k = 0; k < n * 2; k++) o[k] = a->a[k];
	if (files <= 0) return;
	const double need = 2.0 * 0.3 + 0.06;   /* 2 RIDER_RAD + BAND_CLEAR */
	const double len2 = 2.0 * 0.7;          /* 2 RIDER_HALF */
	for (int pass = 0; pass < 8; pass++) {
		int moved = 0;
		for (int64_t i = 0; i < n; i++) {
			int64_t f = i % files;
			int64_t js[4] = { i + 1, i + files - 1, i + files, i + files + 1 };
			for (int q = 0; q < 4; q++) {
				int64_t j = js[q];
				if (j >= n || (j == i + 1 && f == files - 1) || (j == i + files - 1 && f == 0) || (j == i + files + 1 && f == files - 1)) continue;
				float dx = o[j * 2] - o[i * 2];
				float dy = o[j * 2 + 1] - o[i * 2 + 1];
				double ay = fabs((double)dy) - len2;
				double gy = ay < 0.0 ? 0.0 : ay;
				double sg = (double)dy > 0.0 ? 1.0 : ((double)dy < 0.0 ? -1.0 : 0.0);
				float vx = dx;
				float vy = (float)(sg * gy);
				float sq = vx * vx;
				sq = sq + vy * vy;
				float lf = sqrtf(sq);
				double l = (double)lf;
				if (l >= need) continue;
				float ux, uy;
				if (l > 1e-4) { ux = vx / lf; uy = vy / lf; }
				else { ux = (i % 2 == 0) ? 1.0f : -1.0f; uy = 0.0f; }
				float s = (float)(need - l);
				float px = ux * s; px = px * 0.5f;
				float py = uy * s; py = py * 0.5f;
				o[i * 2] = o[i * 2] - px; o[i * 2 + 1] = o[i * 2 + 1] - py;
				o[j * 2] = o[j * 2] + px; o[j * 2 + 1] = o[j * 2 + 1] + py;
				moved = 1;
			}
		}
		if (!moved) break;
	}
}
#pragma float_control(pop)
/* nearest_bend(trail and men, bends) -> for each man, the first bend of the trail nearest him: the same
 * sums as bodies.gd _trail_places makes, in the same single and double precision, so the same bend to
 * the last bit (13 Dec 2026, 3.6: in script, 10 ms the step a column struck). The array: the trail's
 * `bends` points [x, y], then the men [x, y, face] flat. */
#pragma float_control(precise, on, push)
#pragma fp_contract(off)
static void m_nearest_bend(Crowd *c, Args *a, void *r) {
	(void)c;
	int64_t m = a->i[1];
	if (m < 2 || a->an < m * 2) { pfa_out(r, 0); return; }
	const float *t = a->a, *pt = a->a + m * 2;
	int64_t n = (a->an - m * 2) / 3;
	float *o = pfa_out(r, n);
	if (!o) return;
	for (int64_t i = 0; i < n; i++) {
		float px = pt[i * 3], py = pt[i * 3 + 1];
		double best = (double)INFINITY;
		int64_t bj = 0;
		for (int64_t j = 0; j < m - 1; j++) {
			float ax = t[j * 2], ay = t[j * 2 + 1];
			float svx = t[j * 2 + 2] - ax, svy = t[j * 2 + 3] - ay;
			float l2 = svx * svx + svy * svy;
			double f = 0.0;
			if ((double)l2 > 0.0) {
				float dt = (px - ax) * svx + (py - ay) * svy;
				f = (double)dt / (double)l2;
				f = f < 0.0 ? 0.0 : (f > 1.0 ? 1.0 : f);
			}
			float ff = (float)f;
			float qx = ax + svx * ff, qy = ay + svy * ff;
			float dx = px - qx, dy = py - qy;
			float dd = dx * dx + dy * dy;
			if ((double)dd < best) { best = (double)dd; bj = j; }
		}
		o[i] = (float)bj;
	}
}
#pragma float_control(pop)

typedef void (*Impl)(Crowd *, Args *, void *ret);
typedef struct { const char *name, *sig; int ret; Impl fn; const char *argn[12]; } Meth;

/* group(g, side, kind, men, radius, half_length, mass): make a group, or change it */
static void m_group(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G) return;
	if (!G->used) { G->used = 1; G->catchup = 0.8f; G->tgt = -1; G->nok = 0; }
	G->side = (int)a->i[1]; G->kind = (int)a->i[2];
	G->rad = (float)a->f[4]; G->half = (float)a->f[5]; G->mass = (float)a->f[6] > 0 ? (float)a->f[6] : 1.0f;   /* (not used: one weight table, P_MASS, 3.4e) */
	int n = (int)a->i[3]; if (n < 0) n = 0;
	group_size(G, n);
}
/* slots(g, [x, y, face] per man): places in the group's own frame (x across, -y to the front) */
static void m_slots(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G) return;
	int n = (int)(a->an / 3);
	if (n > G->capl) {
		int cp = G->capl ? G->capl : 16; while (cp < n) cp *= 2;
		G->lx = realloc(G->lx, cp * sizeof(float)); G->ly = realloc(G->ly, cp * sizeof(float));
		G->lf = realloc(G->lf, cp * sizeof(float)); G->capl = cp;
	}
	int moved = n != G->nl;
	for (int i = 0; i < n; i++) {
		if (!moved && (G->lx[i] != a->a[i * 3] || G->ly[i] != a->a[i * 3 + 1])) moved = 1;
		G->lx[i] = a->a[i * 3]; G->ly[i] = a->a[i * 3 + 1]; G->lf[i] = a->a[i * 3 + 2];
	}
	G->nl = n;
	if (moved) G->lset = 0;   /* (a new shape: a new grid) */
	/* (places sliding past each other within the group: found 11 Dec, re-forming men following their
	 * places brushed friends, a man on his place not looking at them) */
	if (moved) G->reshape = 2;
}
/* fill(g, [behind, beside, rank, front] per place): a shape not in rows (0.6), for who steps into a fallen man's place
 * and who steps up to an enemy; an empty list: in rows again (files) */
static void m_fill(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G) return;
	int n = (int)(a->an / 4);
	if (n > G->capfill) {
		int cp = G->capfill ? G->capfill : 16; while (cp < n) cp *= 2;
		G->fbh = realloc(G->fbh, cp * sizeof(int)); G->fbs = realloc(G->fbs, cp * sizeof(int));
		G->frk = realloc(G->frk, cp * sizeof(int)); G->ffm = realloc(G->ffm, (size_t)cp); G->capfill = cp;
	}
	for (int i = 0; i < n; i++) {
		G->fbh[i] = (int)a->a[i * 4]; G->fbs[i] = (int)a->a[i * 4 + 1]; G->frk[i] = (int)a->a[i * 4 + 2]; G->ffm[i] = a->a[i * 4 + 3] > 0.5f;
	}
	G->nfill = n;
}
/* dropped(g) -> the places a listed shape emptied in its falls since last asked, each as numbered when it went */
static void m_dropped(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	int n = G ? G->ndrop : 0;
	float *o = pfa_out(r, n);
	for (int i = 0; i < n; i++) o[i] = (float)G->drop[i];
	if (G) G->ndrop = 0;
}
/* world(g, [x, y, face] per man): places on the ground (riders on a route, changing shape) */
static void m_world(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G) return;
	int n = (int)(a->an / 3);
	if (n > G->capw) {
		int cp = G->capw ? G->capw : 16; while (cp < n) cp *= 2;
		G->wx = realloc(G->wx, cp * sizeof(float)); G->wy = realloc(G->wy, cp * sizeof(float));
		G->wf = realloc(G->wf, cp * sizeof(float)); G->capw = cp;
	}
	for (int i = 0; i < n; i++) { G->wx[i] = a->a[i * 3]; G->wy[i] = a->a[i * 3 + 1]; G->wf[i] = a->a[i * 3 + 2]; }
	G->nw = n;
	G->lset = 0;   /* (places on the ground: the grid drawn from them again) */
}
/* world_line(g, slots [x, y per man, the group's own frame], x, y, angle): places on the ground
 * for a block standing in line there (ride.gd line_men) */
static void m_world_line(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G) return;
	int n = (int)(a->an / 2);
	if (n > G->capw) {
		int cp = G->capw ? G->capw : 16; while (cp < n) cp *= 2;
		G->wx = realloc(G->wx, cp * sizeof(float)); G->wy = realloc(G->wy, cp * sizeof(float));
		G->wf = realloc(G->wf, cp * sizeof(float)); G->capw = cp;
	}
	double px = a->f[2], py = a->f[3], ang = a->f[4], rot = ang + 3.14159265358979 * 0.5, co = cos(rot), si = sin(rot);
	for (int i = 0; i < n; i++) {
		double x = a->a[i * 2], y = a->a[i * 2 + 1];
		G->wx[i] = (float)(px + x * co - y * si); G->wy[i] = (float)(py + x * si + y * co); G->wf[i] = (float)ang;
	}
	G->nw = n;
	G->lset = 0;   /* (places on the ground: the grid drawn from them again) */
}
/* place(g, [x, y, face] per man): put the men there at once */
static void m_place(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G || !G->used) return;
	int n = (int)(a->an / 3); if (n > G->n) n = G->n;
	for (int i = 0; i < n; i++) { G->x[i] = a->a[i * 3]; G->y[i] = a->a[i * 3 + 1]; G->f[i] = a->a[i * 3 + 2]; G->fresh[i] = 0; G->ox[i] = G->x[i]; G->oy[i] = G->y[i]; G->vx[i] = G->vy[i] = 0.0f; }
}
/* anchors([g, x, y, angle, speed, mode, target, dir_x, dir_y, press, catchup, files] per group) */
#define ANCHOR_N 23   /* (fleeing the field, not falling back, 3.4a C; the last: its men turned on their spots, 16 Dec 2026) */
static void m_anchors(Crowd *c, Args *a, void *r) {
	for (int64_t q = 0; q + ANCHOR_N <= a->an; q += ANCHOR_N) {
		const float *v = a->a + q;
		Group *G = grp(c, (int)v[0]);
		if (!G || !G->used) continue;
		G->ax = v[1]; G->ay = v[2]; G->aa = v[3]; G->speed = v[4]; G->mode = (int)v[5]; G->tgt = (int)v[6];
		G->dirx = v[7]; G->diry = v[8]; G->press = v[9]; G->catchup = v[10]; G->files = (int)v[11];
		G->flow = v[12] != 0.0f; G->loose = v[13] != 0.0f; G->stepup = v[14] != 0.0f;   /* (3.4c wish 4: his group not fighting, a man with an enemy a few paces before him steps up to him) */
		G->nok = 0;
		for (int j = 0; j < 6; j++) if (v[15 + j] >= 0.0f) G->ok[G->nok++] = (int)v[15 + j];
		G->fleeing = v[21] != 0.0f;
		G->quarter = (int)v[22];
	}
}
static void m_step(Crowd *c, Args *a, void *r) { step(c, (float)a->f[0]); }
/* step_later(dt): the same step, on a thread of its own, while the caller goes on (draws the
 * frame). Any later call but draw waits for it to end, so nobody sees it half done. */
static struct { HANDLE th, go, done; volatile LONG busy, quit; Crowd *c; float dt; int ready; } later;
static DWORD WINAPI later_worker(LPVOID p) {
	for (;;) {
		WaitForSingleObject(later.go, INFINITE);
		if (later.quit) break;
		step(later.c, later.dt);
		SetEvent(later.done);
	}
	return 0;
}
static void later_join(Crowd *c) {
	if (later.busy && (c == NULL || later.c == c)) { WaitForSingleObject(later.done, INFINITE); later.busy = 0; }
}
static void later_stop(void) {
	later_join(NULL);
	if (!later.ready) return;
	later.quit = 1; SetEvent(later.go);
	WaitForSingleObject(later.th, 2000);
	CloseHandle(later.th); CloseHandle(later.go); CloseHandle(later.done);
	later.ready = 0; later.quit = 0;
}
static void m_step_later(Crowd *c, Args *a, void *r) {
	later_join(NULL);
	if (!later.ready) {
		later.go = CreateEventA(NULL, FALSE, FALSE, NULL); later.done = CreateEventA(NULL, FALSE, FALSE, NULL);
		later.th = CreateThread(NULL, 0, later_worker, NULL, 0, NULL);
		later.ready = later.th != NULL;
		if (!later.ready) { step(c, (float)a->f[0]); return; }
	}
	later.c = c; later.dt = (float)a->f[0]; later.busy = 1;
	SetEvent(later.go);
}
/* later_done() -> 1 once the step begun by step_later has ended (or none is under way), else 0; it never
 * waits. A frame that finds the men still walking draws on and looks again next frame (Game Design 3.6). */
static void m_later_done(Crowd *c, Args *a, void *r) {
	(void)c; (void)a;
	float *o = pfa_out(r, 1);
	if (!later.busy) { o[0] = 1.0f; return; }
	if (WaitForSingleObject(later.done, 0) == WAIT_OBJECT_0) { later.busy = 0; o[0] = 1.0f; return; }
	o[0] = 0.0f;
}
/* reset(g): put every man of the group straight at his place at the next step */
static void m_reset(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	if (g >= 0 && g < c->ng && c->gs[g].used) memset(c->gs[g].fresh, 1, (size_t)c->gs[g].n);
}
/* permute(g, order): the men change places in the list (not on the ground): man i becomes the
 * man who was order[i]. A new shape pairs each man with the place he rides to the short way
 * (Ride.match_men); after this, place i is his. */
static void m_permute(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	if (g < 0 || g >= c->ng || !c->gs[g].used) return;
	Group *G = &c->gs[g];
	int n = G->n;
	if (a->an < n) return;
	float *tmp = (float *)malloc(sizeof(float) * (size_t)n * 10);
	uint8_t *fr = (uint8_t *)malloc((size_t)n);
	if (!tmp || !fr) { free(tmp); free(fr); return; }
	for (int i = 0; i < n; i++) {
		int k = (int)a->a[i];
		if (k < 0 || k >= n) k = i;
		tmp[i * 10] = G->x[k]; tmp[i * 10 + 1] = G->y[k]; tmp[i * 10 + 2] = G->f[k]; fr[i] = G->fresh[k]; tmp[i * 10 + 9] = G->fs[k];
		tmp[i * 10 + 3] = G->pfx[k]; tmp[i * 10 + 4] = G->pfy[k]; tmp[i * 10 + 5] = G->pr[k]; tmp[i * 10 + 6] = G->cd[k];
		tmp[i * 10 + 7] = G->vx[k]; tmp[i * 10 + 8] = G->vy[k];   /* (his speed goes with him, 3.4e) */
	}
	for (int i = 0; i < n; i++) { G->x[i] = tmp[i * 10]; G->y[i] = tmp[i * 10 + 1]; G->f[i] = tmp[i * 10 + 2]; G->fresh[i] = fr[i]; G->pfx[i] = tmp[i * 10 + 3]; G->pfy[i] = tmp[i * 10 + 4]; G->pr[i] = tmp[i * 10 + 5]; G->cd[i] = tmp[i * 10 + 6]; G->vx[i] = tmp[i * 10 + 7]; G->vy[i] = tmp[i * 10 + 8]; G->fs[i] = tmp[i * 10 + 9]; G->ox[i] = G->x[i]; G->oy[i] = G->y[i]; }
	free(tmp); free(fr);
	/* his ties go with him (the grid, 3.4f): found 12 Dec 2026, men given new numbers kept the old
	 * numbers' ties, so ties held the wrong men together and riders re-forming knotted into a loop */
	if (G->ln && G->lncap >= n) {
		int *inv = malloc((size_t)n * sizeof(int)), *oln = malloc((size_t)n * 4 * sizeof(int));
		float *olr = malloc((size_t)n * 4 * sizeof(float)), *olm = malloc((size_t)n * 4 * sizeof(float));
		if (inv && oln && olr && olm) {
			for (int i = 0; i < n; i++) inv[i] = i;
			for (int i = 0; i < n; i++) { int k = (int)a->a[i]; if (k >= 0 && k < n) inv[k] = i; }
			memcpy(oln, G->ln, (size_t)n * 4 * sizeof(int)); memcpy(olr, G->lr, (size_t)n * 4 * sizeof(float)); memcpy(olm, G->lm, (size_t)n * 4 * sizeof(float));
			for (int i = 0; i < n; i++) {
				int k = (int)a->a[i]; if (k < 0 || k >= n) k = i;
				for (int s = 0; s < 4; s++) { int j = oln[k * 4 + s]; G->ln[i * 4 + s] = (j >= 0 && j < n) ? inv[j] : -1; G->lr[i * 4 + s] = olr[k * 4 + s]; G->lm[i * 4 + s] = olm[k * 4 + s]; }
			}
		}
		free(inv); free(oln); free(olr); free(olm);
		G->lset = 0;   /* (and drawn again from his new place) */
	}
}
/* kill(g, k, files, front, side, rear): k men of the group fall (Game Design 8.1). Who falls is
 * the man struck: each man's share is the blows on him last step, each at its edge's rate a
 * minute (front, side, rear); a man struck on every side is the likeliest. Nobody struck (an
 * arrow, a man worn out): any man. A fallen man's place is taken by the man behind him in his
 * file, and his by the man behind him, so the file closes up; the gap ends in the back rank,
 * which closes along (files: men in a rank; 0: no ranks, the rest just stay where they are). */
static void m_kill(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	if (g < 0 || g >= c->ng || !c->gs[g].used) return;
	Group *G = &c->gs[g];
	int n = G->n, k = (int)a->i[1], files = (int)a->i[2];
	float rate[3] = { (float)a->f[3], (float)a->f[4], (float)a->f[5] };
	if (k > n) k = n;
	if (k <= 0) return;
	float *w = (float *)malloc(sizeof(float) * (size_t)n);
	int *order = (int *)malloc(sizeof(int) * (size_t)n), *pos = (int *)malloc(sizeof(int) * (size_t)n);
	if (!w || !order || !pos) { free(w); free(order); free(pos); return; }
	float tot = 0.0f;
	for (int i = 0; i < n; i++) {
		/* pressed, a man is that much nearer struck from behind, and may be crushed (3.4d, 11 Dec 2026) */
		float v = G->pr[i] > 0.0f ? 1.0f - p_slow(G->kind, G->pr[i]) : 0.0f;
		w[i] = (rate[0] + (rate[2] - rate[0]) * v) * G->hit[i * 3] + (rate[1] + (rate[2] - rate[1]) * v) * G->hit[i * 3 + 1] + rate[2] * G->hit[i * 3 + 2];
		if (G->cd[i] >= P_DEAD) w[i] = 0.0f;   /* (crushed to death: he falls first, below) */
		tot += w[i]; order[i] = i; pos[i] = i;
	}
	int m = n, crushed_at = 0;
	uint32_t seed = (uint32_t)(c->time * 1000.0f) * 2654435761u ^ (uint32_t)(g + 1) * 40503u;
	for (int q = 0; q < k; q++) {
		seed = seed * 1664525u + 1013904223u;
		float u01 = (float)(seed >> 8) / 16777216.0f;
		int v = -1;
		for (; crushed_at < n; crushed_at++) if (G->cd[crushed_at] >= P_DEAD) { v = crushed_at++; break; }   /* the crushed fall first */
		if (v < 0 && tot > 1e-9f) {
			float t = u01 * tot;
			for (int i = 0; i < n; i++) { if (w[i] <= 0.0f) continue; t -= w[i]; if (t <= 0.0f) { v = i; break; } }
			if (v < 0) for (int i = n - 1; i >= 0; i--) if (w[i] > 0.0f) { v = i; break; }
		}
		if (v < 0) {   /* nobody struck: any man still standing */
			int pick = (int)(u01 * (float)m); if (pick >= m) pick = m - 1;
			v = order[pick];
		}
		tot -= w[v]; if (tot < 0.0f) tot = 0.0f;
		w[v] = 0.0f;
		/* his place empties; the man behind steps into it, and so on down his file */
		int p = pos[v];
		if (files < 0 && G->nfill >= m) {
			/* a shape not in rows (0.6: wedge, square, circle): the man behind him in his file steps up, and so on down
			 * it; the place at its end empties, and the shape is one man thinner there, from the inside where he fell
			 * (nobody else moves: found 16 Dec 2026, closing the whole inner rank of a square along after every fall
			 * moved its far end round the square faster than the men could walk). A front man with nobody behind him:
			 * the men beside him in his rank step across, one place each, to the nearest file with a man behind */
			int h = p, guard = 0;
			for (;;) {
				while (G->fbh[h] >= 0 && G->fbh[h] < m && guard++ < 4 * m) { int b = G->fbh[h]; order[h] = order[b]; pos[order[h]] = h; h = b; }
				if (!G->ffm[h]) break;
				int s = G->fbs[h], k2 = 0;
				while (s >= 0 && s < m && s != h && k2 < 6 && !(G->fbh[s] >= 0 && G->fbh[s] < m)) { s = G->fbs[s]; k2++; }
				if (s < 0 || s >= m || s == h || k2 >= 6 || guard++ > 4 * m) break;
				for (int q2 = h, t2 = G->fbs[h]; ; q2 = t2, t2 = G->fbs[t2]) { order[q2] = order[t2]; pos[order[q2]] = q2; if (t2 == s) break; }
				h = s;
			}
			for (int j = h; j < m - 1; j++) { order[j] = order[j + 1]; pos[order[j]] = j; }   /* (numbers only: nobody moves) */
			/* the list without place h, for the next fall in this call */
			for (int j = 0; j < m; j++) {
				if (G->fbh[j] == h) G->fbh[j] = -1; else if (G->fbh[j] > h) G->fbh[j]--;
				if (G->fbs[j] == h) G->fbs[j] = G->fbs[h] == h ? -1 : G->fbs[h];
				if (G->fbs[j] > h) G->fbs[j]--;
			}
			for (int j = h; j < m - 1; j++) { G->fbh[j] = G->fbh[j + 1]; G->fbs[j] = G->fbs[j + 1]; G->frk[j] = G->frk[j + 1]; G->ffm[j] = G->ffm[j + 1]; }
			G->nfill = m - 1;
			if (G->ndrop >= G->capdrop) { G->capdrop = G->capdrop ? G->capdrop * 2 : 16; G->drop = realloc(G->drop, (size_t)G->capdrop * sizeof(int)); }
			G->drop[G->ndrop++] = h;
		} else
		if (files > 0) {
			int h = p;
			int last0 = ((m - 1) / files) * files;   /* the back rank begins here */
			for (;;) {
				while (h + files < m) { order[h] = order[h + files]; pos[order[h]] = h; h += files; }
				if (h >= last0 || h == m - 1 || h % files == 0) break;
				/* no man behind him in his file: the man beside him steps across (your words: "The closest man basically
				 * replaces them, in any situation"), and so the row closes along to the next file with a man behind; found
				 * 16 Dec 2026: the last of the back rank came up instead, from as far as the other end of the line, and
				 * while he walked the enemy at that end stepped into the empty places */
				order[h] = order[h - 1]; pos[order[h]] = h; h--;
			}
			if (h >= last0) {
				for (int j = h; j < m - 1; j++) { order[j] = order[j + 1]; pos[order[j]] = j; }   /* the back rank closes along */
			} else if (h != m - 1) {
				order[h] = order[m - 1]; pos[order[h]] = h;   /* (none beside him either: the last of the back rank comes up) */
			}
		} else {
			for (int j = p; j < m - 1; j++) { order[j] = order[j + 1]; pos[order[j]] = j; }
		}
		pos[v] = -1;
		m--;
		if (tot <= 1e-9f) tot = 0.0f;   /* (a fallen man is never picked again: his share is 0, and he is out of the order) */
	}
	/* the survivors, in their new order */
	float *nx = (float *)malloc(sizeof(float) * (size_t)m * 13);
	uint8_t *nf = (uint8_t *)malloc((size_t)m * 4);
	if (nx && nf) {
		for (int j = 0; j < m; j++) {
			int o = order[j];
			nx[j * 13] = G->x[o]; nx[j * 13 + 1] = G->y[o]; nx[j * 13 + 2] = G->f[o];
			nx[j * 13 + 3] = G->tx[o]; nx[j * 13 + 4] = G->ty[o]; nx[j * 13 + 5] = G->tf[o];
			nx[j * 13 + 6] = G->pfx[o]; nx[j * 13 + 7] = G->pfy[o]; nx[j * 13 + 8] = G->pr[o]; nx[j * 13 + 9] = G->cd[o];
			nx[j * 13 + 12] = G->fs[o]; nx[j * 13 + 10] = G->vx[o]; nx[j * 13 + 11] = G->vy[o];   /* (his speed goes with him, 3.4e) */
			nf[j * 4] = G->fresh[o]; nf[j * 4 + 1] = G->hit[o * 3]; nf[j * 4 + 2] = G->hit[o * 3 + 1]; nf[j * 4 + 3] = G->hit[o * 3 + 2];
		}
		for (int j = 0; j < m; j++) {
			G->x[j] = nx[j * 13]; G->y[j] = nx[j * 13 + 1]; G->f[j] = nx[j * 13 + 2];
			G->tx[j] = nx[j * 13 + 3]; G->ty[j] = nx[j * 13 + 4]; G->tf[j] = nx[j * 13 + 5];
			G->pfx[j] = nx[j * 13 + 6]; G->pfy[j] = nx[j * 13 + 7]; G->pr[j] = nx[j * 13 + 8]; G->cd[j] = nx[j * 13 + 9];
			G->fs[j] = nx[j * 13 + 12]; G->vx[j] = nx[j * 13 + 10]; G->vy[j] = nx[j * 13 + 11]; G->ox[j] = G->x[j]; G->oy[j] = G->y[j];
			G->fresh[j] = nf[j * 4]; G->hit[j * 3] = nf[j * 4 + 1]; G->hit[j * 3 + 1] = nf[j * 4 + 2]; G->hit[j * 3 + 2] = nf[j * 4 + 3];
		}
		/* the survivors' ties go with them, a fallen man's are cut (the grid, 3.4f): found 12 Dec 2026,
		 * left by number, they tied the wrong men together after every death */
		if (G->ln && G->lncap >= n) {
			int *inv = malloc((size_t)n * sizeof(int)), *oln = malloc((size_t)m * 4 * sizeof(int));
			float *olr = malloc((size_t)m * 4 * sizeof(float)), *olm = malloc((size_t)m * 4 * sizeof(float));
			if (inv && oln && olr && olm) {
				for (int i = 0; i < n; i++) inv[i] = -1;
				for (int j = 0; j < m; j++) inv[order[j]] = j;
				for (int j = 0; j < m; j++) for (int s = 0; s < 4; s++) { int o = order[j] * 4 + s; int q = G->ln[o]; oln[j * 4 + s] = (q >= 0 && q < n) ? inv[q] : -1; olr[j * 4 + s] = G->lr[o]; olm[j * 4 + s] = G->lm[o]; }
				memcpy(G->ln, oln, (size_t)m * 4 * sizeof(int)); memcpy(G->lr, olr, (size_t)m * 4 * sizeof(float)); memcpy(G->lm, olm, (size_t)m * 4 * sizeof(float));
				for (int q = m * 4; q < n * 4; q++) G->ln[q] = -1;
			}
			free(inv); free(oln); free(olr); free(olm);
			G->lset = 0;   /* (and drawn again: the man behind a fallen one steps up into his place) */
		}
		G->n = m;
	}
	free(nx); free(nf); free(w); free(order); free(pos);
}
static void m_remove(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	if (g >= 0 && g < c->ng && c->gs[g].used) group_free(&c->gs[g]);
}
/* bodies(g) -> [x, y, face] per man */
static void m_bodies(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	int n = G ? G->n : 0;
	float *o = pfa_out(r, (int64_t)n * 3);
	for (int i = 0; i < n; i++) { o[i * 3] = G->x[i]; o[i * 3 + 1] = G->y[i]; o[i * 3 + 2] = G->f[i]; }
}
/* squeeze(g) -> per man, last step: the shoves on him added up, minus how far they moved him (m; 3.4d) */
static void m_squeeze(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	int n = G ? G->n : 0;
	float *o = pfa_out(r, (int64_t)n);
	for (int i = 0; i < n; i++) o[i] = G->sq[i];
}
/* pressure(g) -> per man, last step: the pressure on him (N; 3.4d, 11 Dec 2026) */
static void m_pressure(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	int n = G ? G->n : 0;
	float *o = pfa_out(r, (int64_t)n);
	for (int i = 0; i < n; i++) o[i] = G->pr[i];
}
/* flee_to(g, x, y): running, it gathers at (x, y) (8.6); x NaN: no such place */
static void m_flee_to(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G || !G->used) return;
	float x = (float)a->f[1], y = (float)a->f[2];
	if (x != x || y != y) { G->goal = 0; G->fset = 0; return; }
	if (!G->goal || fabsf(x - G->gx) + fabsf(y - G->gy) > 1.0f) G->fage = -1e9f;   /* a new place: the map again at once */
	G->gx = x; G->gy = y; G->goal = 1;
}
/* way_out(g) -> [the share of its men (0..1) with a way out past the enemy, and where the way
 * out from the middle of them comes out (x, y)]: by the nearest gap, no place to gather at yet (8.6) */
static void m_way_out(Crowd *c, Args *a, void *r) {
	float *o = pfa_out(r, 3);
	o[0] = 0.0f; o[1] = o[2] = NAN;
	Group *G = grp(c, (int)a->i[0]);
	if (!G || !G->used || G->n == 0) return;
	float gx = G->gx, gy = G->gy; int goal = G->goal;
	G->goal = 0; G->fset = 0;
	flee_map(c, G);
	int ok = 0, mid = 0; float mx = 0.0f, my = 0.0f, best = F_INF;
	for (int i = 0; i < G->n; i++) { mx += G->x[i]; my += G->y[i]; }
	mx /= G->n; my /= G->n;
	for (int i = 0; i < G->n; i++) {
		int x = (int)floorf((G->x[i] - G->fx0) / G->fcs), y = (int)floorf((G->y[i] - G->fy0) / G->fcs);
		float wx, wy, v = (x < 0 || y < 0 || x >= G->fw || y >= G->fh) ? 0.0f : G->fd[y * G->fw + x];
		int has = (v >= 0.0f && v < F_INF) || (flee_way(G, G->x[i], G->y[i], &wx, &wy) && (wx != 0.0f || wy != 0.0f));
		if (has) {
			ok++;
			float d = (G->x[i] - mx) * (G->x[i] - mx) + (G->y[i] - my) * (G->y[i] - my);
			if (d < best) { best = d; mid = i; }
		}
	}
	o[0] = (float)ok / (float)G->n;
	if (ok > 0) {   /* follow the way from the man nearest the middle until it leaves the map */
		float px = G->x[mid], py = G->y[mid];
		for (int s = 0; s < 4000; s++) {
			int x = (int)floorf((px - G->fx0) / G->fcs), y = (int)floorf((py - G->fy0) / G->fcs);
			if (x <= 0 || y <= 0 || x >= G->fw - 1 || y >= G->fh - 1) break;
			float wx, wy;
			if (!flee_way(G, px, py, &wx, &wy) || (wx == 0.0f && wy == 0.0f)) break;
			px += wx * G->fcs * 0.5f; py += wy * G->fcs * 0.5f;
		}
		o[1] = px; o[2] = py;
	}
	G->goal = goal; G->gx = gx; G->gy = gy;
	G->fset = 0; G->fage = -1e9f;   /* (the real map is drawn when it runs) */
}
/* near(g, x, y, r) -> how many of its men stand within r of (x, y) */
static void m_near(Crowd *c, Args *a, void *r) {
	float *o = pfa_out(r, 1);
	o[0] = 0.0f;
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	if (!G) return;
	float x = (float)a->f[1], y = (float)a->f[2], rr = (float)a->f[3] * (float)a->f[3];
	int k = 0;
	for (int i = 0; i < G->n; i++) { float dx = G->x[i] - x, dy = G->y[i] - y; if (dx * dx + dy * dy <= rr) k++; }
	o[0] = (float)k;
}
/* pressed(g) -> [how much worse the blows on its front, side, rear fall (0..1), men crushed a
 * to death since last asked, the most pressure on any man (N), men over their crush mark] (3.4d, 11 Dec 2026) */
static void m_pressed(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	float *o = pfa_out(r, 6);
	memset(o, 0, 6 * sizeof(float));
	if (!G) return;
	o[0] = G->vul[0]; o[1] = G->vul[1]; o[2] = G->vul[2]; o[3] = (float)G->crushed; o[4] = G->pmost; o[5] = (float)G->nover;
	G->crushed = 0;   /* (told once) */
}
/* touching(g) -> each man of g: the enemy group he touched in the last step, or -1 */
static void m_touching(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	int n = G ? G->n : 0;
	float *o = pfa_out(r, n);
	for (int i = 0; i < n; i++) o[i] = (G->tfoe && i < G->captfoe) ? (float)G->tfoe[i] : -1.0f;
}
/* contacts() -> [g, foe, his men striking g's front, side, rear, g's men touching him] */
static void m_contacts(Crowd *c, Args *a, void *r) {
	float *o = pfa_out(r, (int64_t)c->nrec * 6);
	for (int q = 0; q < c->nrec; q++) {
		Rec *R = &c->recs[q];
		o[q * 6] = (float)R->g; o[q * 6 + 1] = (float)R->foe;
		o[q * 6 + 2] = (float)R->a[0]; o[q * 6 + 3] = (float)R->a[1]; o[q * 6 + 4] = (float)R->a[2];
		o[q * 6 + 5] = (float)R->touched;
	}
}
/* report(g) -> [centre x, y, how far the men stand behind their places along the front
 * (mean, metres), men more than half a metre off their places, bounds x0, y0, x1, y1, men
 * walking into open ground this step (3.4b)] */
static void m_report(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	float *o = pfa_out(r, 12);
	memset(o, 0, 9 * sizeof(float));
	if (!G || G->n == 0) return;
	float fx = cosf(G->aa), fy = sinf(G->aa), sx = 0, sy = 0, lag = 0; int off = 0;
	for (int i = 0; i < G->n; i++) {
		sx += G->x[i]; sy += G->y[i];
		float dx = G->tx[i] - G->x[i], dy = G->ty[i] - G->y[i];
		lag += dx * fx + dy * fy;
		if (dx * dx + dy * dy > 0.25f) off++;
	}
	o[0] = sx / G->n; o[1] = sy / G->n; o[2] = lag / G->n; o[3] = (float)off;
	o[4] = G->bx0; o[5] = G->by0; o[6] = G->bx1; o[7] = G->by1;
	o[8] = (float)G->flowing;
}
/* draw(g, from, to, reverse, side, fade, id_r) -> the men from..to-1 (in reverse if asked) as
 * MultiMesh 2D instances: a transform and the custom data (face, own shade, side, fade) */
static void m_draw(Crowd *c, Args *a, void *r) {
	int g = (int)a->i[0];
	Group *G = g >= 0 && g < c->ng && c->gs[g].used ? &c->gs[g] : NULL;
	int from = (int)a->i[1], to = (int)a->i[2];
	if (!G) { pfa_out(r, 0); return; }
	if (from < 0) from = 0; if (to > G->n) to = G->n;
	int n = to > from ? to - from : 0;
	float *o = pfa_out(r, (int64_t)n * 12);
	int rev = (int)a->i[3];
	float side = (float)a->f[4], fade = (float)a->f[5], id_r = (float)a->f[6];
	for (int q = 0; q < n; q++) {
		int i = rev ? to - 1 - q : from + q;
		float *b = o + q * 12;
		b[0] = 1; b[1] = 0; b[2] = 0; b[3] = G->x[i];
		b[4] = 0; b[5] = 1; b[6] = 0; b[7] = G->y[i];
		b[8] = G->f[i];
		float sh = id_r + (float)i * 0.7548777f;
		b[9] = sh - floorf(sh);
		b[10] = side; b[11] = fade;
	}
}

static void m_clear(Crowd *c, Args *a, void *r) {
	for (int g = 0; g < c->ng; g++) if (c->gs[g].used) group_free(&c->gs[g]);
	c->nrec = 0; c->time = 0;
}
static void m_prof(Crowd *c, Args *a, void *r) {
	LARGE_INTEGER fq; QueryPerformanceFrequency(&fq);
	float *o = pfa_out(r, 20);
	for (int k = 8; k < 12; k++) { o[16 + k - 8] = (float)(prof_t[k] * 1000.0 / (double)fq.QuadPart); prof_t[k] = 0; }   /* (16-19: pressure: contacts, held, passes, sums) */
	o[14] = (float)(prof_t[6] * 1000.0 / (double)fq.QuadPart); o[15] = (float)(prof_t[7] * 1000.0 / (double)fq.QuadPart); prof_t[6] = prof_t[7] = 0;   /* (14: pressure, 15: the maps of the way out) */
	for (int k = 0; k < 6; k++) { o[k] = (float)(prof_t[k] * 1000.0 / (double)fq.QuadPart); prof_t[k] = 0; }
	for (int k = 0; k < 3; k++) { o[6 + k] = (float)(prof_n[k] * 1000.0 / (double)fq.QuadPart); prof_n[k] = 0; }   /* (6-8: the three parts of move) */
	for (int k = 3; k < 8; k++) { o[6 + k] = (float)prof_n[k]; prof_n[k] = 0; }   /* (9-13: CROWD_DIAG counts) */
}

/* Riders on the move flow like water but don't touch each other (Game Design 3.4d: "cavalry
 * moving like water, doesn't mean they're touching each other"): each drifts only inside his own
 * gap. A horse is a line COL_HALF each way along its facing with COL_RAD round it (bodies.gd
 * RIDER_BODY); COL_CLEAR is the least room left between two; COL_TILT the most a horse turns off
 * the stream's way. */
#define COL_RAD 0.3f
#define COL_HALF 0.7f
#define COL_CLEAR 0.06f
#define COL_TILT 0.04f

/* Where the rows ride: back along the trail from its newest end, rd apart on the straight. Through
 * a bend the inner side of the stream is shorter than its middle, so the rows space out there,
 * just enough that the riders on the inside keep rd between them (3.4d: no touching for no
 * reason): s >= rd / cos(a/2) + 2 W tan(a/2), a the turn between two rows, W how far their riders
 * ride out on the inside. sm gets x, y, dx, dy per row; the return is how far back the tail ends. */
#define COL_TURN_MAX 2.4
static double col_rows(const float *tr, int tn, double rd, int rows, const double *wl, const double *wr, double *sm) {
	int i = tn - 1, k = 0;
	double d0x = 1.0, d0y = 0.0, acc = 0.0, at = 0.0, want = rd * 0.5;   /* acc: how far back trail[i] is */
	if (tn > 1) {
		double dx = tr[2] - tr[0], dy = tr[3] - tr[1], l = sqrt(dx * dx + dy * dy);
		if (l > 0.0) { d0x = dx / l; d0y = dy / l; }
	}
	while (k < rows) {
		double sx, sy, l, ex, ey;   /* the piece of trail from acc back to acc + l, going (sx, sy) */
		if (i <= 0) { sx = d0x; sy = d0y; l = 1e30; ex = tr[0]; ey = tr[1]; }
		else {
			sx = (double)tr[i * 2] - tr[i * 2 - 2]; sy = (double)tr[i * 2 + 1] - tr[i * 2 - 1];
			l = sqrt(sx * sx + sy * sy);
			if (l < 0.0001) { i--; continue; }
			sx /= l; sy /= l; ex = tr[i * 2]; ey = tr[i * 2 + 1];
		}
		if (k > 0) {
			/* the turn from this piece to the row before, and which side is the inside */
			double px = sm[k * 4 - 2], py = sm[k * 4 - 1];
			double cr = sx * py - sy * px, dt = sx * px + sy * py;
			double ang = atan2(fabs(cr), dt); if (ang > COL_TURN_MAX) ang = COL_TURN_MAX;
			double w = cr > 0.0 ? (wl[k - 1] > wl[k] ? wl[k - 1] : wl[k]) : (wr[k - 1] > wr[k] ? wr[k - 1] : wr[k]);
			if (w < 0.0) w = 0.0;
			want = at + rd / cos(ang * 0.5) + 2.0 * w * tan(ang * 0.5);
		}
		if (acc + l >= want) {
			double w = want > acc ? want - acc : 0.0;
			sm[k * 4] = ex - sx * w; sm[k * 4 + 1] = ey - sy * w; sm[k * 4 + 2] = sx; sm[k * 4 + 3] = sy;
			at = acc + w; k++;
		} else { acc += l; i--; }
	}
	return at + rd * 0.5;
}

/* column(men, trail [x, y per point], frontage, rank_depth, t, seed) -> [x, y, face] per man, and
 * last how far back along the trail the column's tail is: riders in a column along the trail
 * (ride.gd column_men_gd: the same layout, done here for speed) */
static void m_column(Crowd *c, Args *a, void *r) {
	int n = (int)a->i[0];
	int tn = (int)(a->an / 2);
	const float *tr = a->a;
	double fr = a->f[2], rd = a->f[3], t = a->f[4], seed = a->f[5];
	if (n <= 0 || tn <= 0) { pfa_out(r, 0); return; }
	int files = n < 10 ? n : 10;
	int rows = (n + files - 1) / files;
	double *sm = (double *)malloc(sizeof(double) * (size_t)rows * 6 + sizeof(double) * (size_t)n * 2);
	if (!sm) { pfa_out(r, 0); return; }
	double *wl = sm + rows * 4, *wr = wl + rows, *lt = wr + rows, *lg = lt + n;
	for (int k = 0; k < rows; k++) { wl[k] = -1e30; wr[k] = -1e30; }
	/* each rider's place across and along his row first (it doesn't hang on where the row is) */
	for (int i = 0; i < n; i++) {
		int rr = i / files, f = i % files;
		double swell = 1.0 + 0.5 * sin(rr * 0.17 + seed) + 0.25 * sin(rr * 0.53 + seed * 2.3);
		swell = (swell > 0.77 ? swell : 0.77) * (rr < 4 ? 1.25 : 1.0);
		double lat = ((f + 0.5) * fr - files * fr * 0.5) * swell * 1.3;
		double v1 = i * 0.7548777 + seed, v2 = i * 0.5698403 + seed * 0.37, v3 = i * 0.4142136 + seed * 0.71;
		double h1 = v1 - floor(v1) - 0.5, h2 = v2 - floor(v2) - 0.5, h3 = v3 - floor(v3);
		/* the whole stream snakes (shared by a row, so it moves no rider towards his neighbour) */
		lat += sin(rr * 0.06 - t * 0.35 + seed) * 4.0 + sin(rr * 0.15 - t * 0.6 + seed * 1.7) * 1.5;
		/* each rider drifts only inside his own gap, half of it each way (3.4d: no touching for no reason) */
		double gl = fr * swell * 1.3 - 2.0 * COL_RAD - COL_CLEAR - 2.0 * COL_HALF * COL_TILT;
		double ga = rd - 2.0 * (COL_RAD + COL_HALF) - COL_CLEAR;
		double al = gl > 0.0 ? gl * 0.5 : 0.0, aa = ga > 0.0 ? ga * 0.5 : 0.0;
		double ph = i * 2.3999632 + seed;
		lat += al * (h1 + 0.5 * sin(t * (0.25 + 0.2 * (h1 + 0.5)) + ph));
		/* a few on the outer files straggle out to the side, where no one rides */
		if (h3 > 0.93 && (f == 0 || f == files - 1)) lat += (f == 0 ? -1.0 : 1.0) * fr * (1.0 + (h3 - 0.93) * 40.0);
		lt[i] = lat;
		lg[i] = aa * (h2 + 0.5 * sin(t * (0.2 + 0.2 * (h2 + 0.5)) + ph * 1.3));
		if (lat > wl[rr]) wl[rr] = lat;
		if (-lat > wr[rr]) wr[rr] = -lat;
	}
	double len = col_rows(tr, tn, rd, rows, wl, wr, sm);
	float *o = pfa_out(r, (int64_t)n * 3 + 1);
	for (int i = 0; i < n; i++) {
		int rr = i / files;
		double dx = sm[rr * 4 + 2], dy = sm[rr * 4 + 3];
		double v1 = i * 0.7548777 + seed, h1 = v1 - floor(v1) - 0.5;
		o[i * 3] = (float)(sm[rr * 4] - dy * lt[i] - dx * lg[i]);
		o[i * 3 + 1] = (float)(sm[rr * 4 + 1] + dx * lt[i] - dy * lg[i]);
		o[i * 3 + 2] = (float)(atan2(dy, dx) + h1 * 2.0 * COL_TILT);
	}
	o[n * 3] = (float)len;
	free(sm);
}

static void m_count(Crowd *c, Args *a, void *r) {
	float *o = pfa_out(r, 1);
	o[0] = (float)c->total;
}

static Meth METHODS[] = {
	{ "group", "iiiifff", 0, m_group, { "g", "side", "kind", "men", "radius", "half_length", "mass" } },
	{ "slots", "ia", 0, m_slots, { "g", "places" } },
	{ "fill", "ia", 0, m_fill, { "g", "links" } },
	{ "dropped", "i", 1, m_dropped, { "g" } },
	{ "world", "ia", 0, m_world, { "g", "places" } },
	{ "place", "ia", 0, m_place, { "g", "places" } },
	{ "anchors", "a", 0, m_anchors, { "data" } },
	{ "step", "f", 0, m_step, { "dt" } },
	{ "step_later", "f", 0, m_step_later, { "dt" } },
	{ "remove", "i", 0, m_remove, { "g" } },
	{ "kill", "iiifff", 0, m_kill, { "g", "men", "files", "front", "side", "rear" } },
	{ "reset", "i", 0, m_reset, { "g" } },
	{ "permute", "ia", 0, m_permute, { "g", "order" } },
	{ "bodies", "i", 1, m_bodies, { "g" } },
	{ "contacts", "", 1, m_contacts, { 0 } },
	{ "touching", "i", 1, m_touching, { "g" } },
	{ "squeeze", "i", 1, m_squeeze, { "g" } },
	{ "pressure", "i", 1, m_pressure, { "g" } },
	{ "pressed", "i", 1, m_pressed, { "g" } },
	{ "flee_to", "iff", 0, m_flee_to, { "g", "x", "y" } },
	{ "way_out", "i", 1, m_way_out, { "g" } },
	{ "near", "ifff", 1, m_near, { "g", "x", "y", "r" } },
	{ "report", "i", 1, m_report, { "g" } },
	{ "clear", "", 0, m_clear, { 0 } },
	{ "draw", "iiiifff", 1, m_draw, { "g", "from", "to", "reverse", "side", "fade", "id_r" } },
	{ "total", "", 1, m_count, { 0 } },
	{ "later_done", "", 1, m_later_done, { 0 } },
	{ "prof", "", 1, m_prof, { 0 } },
	{ "world_line", "iafff", 0, m_world_line, { "g", "slots", "x", "y", "angle" } },
	{ "column", "iaffff", 1, m_column, { "men", "trail", "frontage", "rank_depth", "t", "seed" } },
	{ "keep_clear", "ai", 1, m_keep_clear, { "points", "files" } },
	{ "nearest_bend", "ai", 1, m_nearest_bend, { "points", "bends" } },
};
#define NMETH (int)(sizeof(METHODS) / sizeof(METHODS[0]))

static int may_overlap(Meth *M) { return M->fn == m_draw || M->fn == m_count || M->fn == m_column || M->fn == m_keep_clear || M->fn == m_later_done; }
static void ptrcall(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
	Meth *M = ud; Args A; memset(&A, 0, sizeof A);
	if (!may_overlap(M)) later_join((Crowd *)inst);
	for (int k = 0; M->sig[k]; k++) {
		char t = M->sig[k];
		if (t == 'i') { A.i[k] = *(const int64_t *)args[k]; A.f[k] = (double)A.i[k]; }
		else if (t == 'f') { A.f[k] = *(const double *)args[k]; A.i[k] = (int64_t)A.f[k]; }
		else A.a = pfa_read(args[k], &A.an);
	}
	M->fn((Crowd *)inst, &A, M->ret ? ret : NULL);
}

static void call(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstVariantPtr *args, GDExtensionInt argc, GDExtensionVariantPtr ret, GDExtensionCallError *err) {
	Meth *M = ud; Args A; memset(&A, 0, sizeof A);
	if (!may_overlap(M)) later_join((Crowd *)inst);
	int need = (int)strlen(M->sig);
	if (argc != need) {
		err->error = argc < need ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		err->expected = need; err->argument = 0;
		return;
	}
	PFA tmp; int have_tmp = 0;
	for (int k = 0; k < need; k++) {
		char t = M->sig[k];
		GDExtensionVariantType vt = var_type(args[k]);
		if (t == 'a') {
			if (vt != GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY) goto bad;
			var_to_pfa(&tmp, (GDExtensionVariantPtr)args[k]); have_tmp = 1;
			A.a = pfa_read(&tmp, &A.an);
		} else if (vt == GDEXTENSION_VARIANT_TYPE_INT) {
			var_to_int(&A.i[k], (GDExtensionVariantPtr)args[k]); A.f[k] = (double)A.i[k];
		} else if (vt == GDEXTENSION_VARIANT_TYPE_FLOAT) {
			var_to_float(&A.f[k], (GDExtensionVariantPtr)args[k]); A.i[k] = (int64_t)A.f[k];
		} else {
		bad:
			err->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT; err->argument = k;
			err->expected = t == 'a' ? GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY : (t == 'i' ? GDEXTENSION_VARIANT_TYPE_INT : GDEXTENSION_VARIANT_TYPE_FLOAT);
			if (have_tmp) pfa_dtor(&tmp);
			return;
		}
	}
	err->error = GDEXTENSION_CALL_OK;
	if (M->ret) {
		PFA out; pfa_ctor(&out, NULL);
		M->fn((Crowd *)inst, &A, &out);
		pfa_to_var(ret, &out);
		pfa_dtor(&out);
	} else M->fn((Crowd *)inst, &A, NULL);
	if (have_tmp) pfa_dtor(&tmp);
}

/* ------------------------------------------------------------------ the class */
static GDExtensionObjectPtr create(void *ud, GDExtensionBool notify) {
	GDExtensionObjectPtr obj = construct_obj(&sn_parent);
	Crowd *c = calloc(1, sizeof(Crowd));
	set_instance(obj, &sn_class, c);
	return obj;
}

static void destroy(void *ud, GDExtensionClassInstancePtr inst) {
	Crowd *c = inst;
	if (!c) return;
	later_join(c);
	for (int g = 0; g < c->ng; g++) if (c->gs[g].used) group_free(&c->gs[g]);
	free(c->gs); free(c->mg); free(c->mi); free(c->cell_start); free(c->cell_items);
	free(c->slot_g); free(c->slot_e); free(c->recs);
	free(c->VX); free(c->VY); free(c->PX); free(c->PY); free(c->QA); free(c->QX); free(c->QY); free(c->X); free(c->Y); free(c->HX); free(c->HY); free(c->RA); free(c->W); free(c->S); free(c->TK); free(c->BK); free(c->NP);
	free(c);
}

static void init(void *ud, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
	sn_class = mk_sn("Crowd"); sn_parent = mk_sn("RefCounted"); sn_empty = mk_sn("");
	SN s_size = mk_sn("size"), s_resize = mk_sn("resize");
	pfa_size_fn = bm_get(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, &s_size, 3173160232LL);
	pfa_resize_fn = bm_get(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, &s_resize, 848867239LL);
	pfa_ctor = ctor_get(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, 0);
	pfa_dtor = dtor_get(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	pfa_to_var = vfrom_get(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	var_to_pfa = vto_get(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	var_to_int = vto_get(GDEXTENSION_VARIANT_TYPE_INT);
	var_to_float = vto_get(GDEXTENSION_VARIANT_TYPE_FLOAT);

	GDExtensionClassCreationInfo6 ci; memset(&ci, 0, sizeof ci);
	ci.is_exposed = 1;
	ci.create_instance_func = create;
	ci.free_instance_func = destroy;
	reg_class(g_lib, &sn_class, &sn_parent, &ci);

	static STR empty_str;
	s_new(&empty_str, "");
	for (int q = 0; q < NMETH; q++) {
		Meth *M = &METHODS[q];
		SN name = mk_sn(M->name);
		int n = (int)strlen(M->sig);
		GDExtensionPropertyInfo pi[12]; GDExtensionClassMethodArgumentMetadata md[12]; SN an[12];
		for (int k = 0; k < n; k++) {
			an[k] = mk_sn(M->argn[k] ? M->argn[k] : "arg");
			char t = M->sig[k];
			pi[k].type = t == 'i' ? GDEXTENSION_VARIANT_TYPE_INT : (t == 'f' ? GDEXTENSION_VARIANT_TYPE_FLOAT : GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
			pi[k].name = &an[k]; pi[k].class_name = &sn_empty; pi[k].hint = 0; pi[k].hint_string = &empty_str; pi[k].usage = 6;
			md[k] = t == 'i' ? GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64 : (t == 'f' ? GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE : GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
		}
		GDExtensionPropertyInfo rpi; SN rname = mk_sn("");
		rpi.type = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY; rpi.name = &rname; rpi.class_name = &sn_empty;
		rpi.hint = 0; rpi.hint_string = &empty_str; rpi.usage = 6;
		GDExtensionClassMethodInfo mi; memset(&mi, 0, sizeof mi);
		mi.name = &name; mi.method_userdata = M; mi.call_func = call; mi.ptrcall_func = ptrcall;
		mi.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
		mi.has_return_value = (GDExtensionBool)M->ret;
		mi.return_value_info = M->ret ? &rpi : NULL;
		mi.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
		mi.argument_count = (uint32_t)n; mi.arguments_info = n ? pi : NULL; mi.arguments_metadata = n ? md : NULL;
		reg_method(g_lib, &sn_class, &mi);
	}
}

static void deinit(void *ud, GDExtensionInitializationLevel level) { if (level == GDEXTENSION_INITIALIZATION_SCENE) { later_stop(); pool_stop(); } }

EXPORT GDExtensionBool crowd_init(GDExtensionInterfaceGetProcAddress gpa, GDExtensionClassLibraryPtr lib, GDExtensionInitialization *r) {
	g_lib = lib;
	sn_new = (void *)gpa("string_name_new_with_latin1_chars");
	s_new = (void *)gpa("string_new_with_latin1_chars");
	construct_obj = (void *)gpa("classdb_construct_object2");
	set_instance = (void *)gpa("object_set_instance");
	reg_class = (void *)gpa("classdb_register_extension_class6");
	reg_method = (void *)gpa("classdb_register_extension_class_method");
	vfrom_get = (void *)gpa("get_variant_from_type_constructor");
	vto_get = (void *)gpa("get_variant_to_type_constructor");
	bm_get = (void *)gpa("variant_get_ptr_builtin_method");
	ctor_get = (void *)gpa("variant_get_ptr_constructor");
	dtor_get = (void *)gpa("variant_get_ptr_destructor");
	pfa_index = (void *)gpa("packed_float32_array_operator_index");
	pfa_index_c = (void *)gpa("packed_float32_array_operator_index_const");
	var_type = (void *)gpa("variant_get_type");
	if (!sn_new || !reg_class || !construct_obj || !pfa_index) return 0;
	r->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r->userdata = NULL;
	r->initialize = init;
	r->deinitialize = deinit;
	return 1;
}
