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
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#undef near
#undef far
/* (timing, for the frame-rate checks) */
static double prof_t[8]; static double prof_n[8];   /* (prof_n: spare counters for a timing check) */
static int64_t prof_now(void) { LARGE_INTEGER t; QueryPerformanceCounter(&t); return t.QuadPart; }

/* ------------------------------------------------------------------ the helpers (threads)
 * A step's work is split into tasks that touch disjoint men, so it gives the same result
 * however many threads run them, and in whatever order. */
typedef void (*TaskFn)(void *ctx, int t);
#define POOL_MAX 15
static struct {
	HANDLE th[POOL_MAX], go[POOL_MAX], done[POOL_MAX];
	int n, ready; volatile LONG next, quit; int count; TaskFn fn; void *ctx;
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
	for (;;) {
		WaitForSingleObject(pool.go[w], INFINITE);
		if (pool.quit) break;
		pool_run();
		SetEvent(pool.done[w]);
	}
	SetEvent(pool.done[w]);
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
	for (int w = 0; w < n; w++) {
		pool.go[w] = CreateEventA(NULL, FALSE, FALSE, NULL);
		pool.done[w] = CreateEventA(NULL, FALSE, FALSE, NULL);
		pool.th[w] = CreateThread(NULL, 0, pool_worker, (LPVOID)(intptr_t)w, 0, NULL);
		if (!pool.th[w]) break;
		pool.n = w + 1;
	}
}
static void pool_stop(void) {
	if (!pool.ready) return;
	pool.quit = 1;
	for (int w = 0; w < pool.n; w++) SetEvent(pool.go[w]);
	if (pool.n) WaitForMultipleObjects(pool.n, pool.th, TRUE, 2000);
	for (int w = 0; w < pool.n; w++) { CloseHandle(pool.th[w]); CloseHandle(pool.go[w]); CloseHandle(pool.done[w]); }
	pool.n = 0; pool.ready = 0; pool.quit = 0;
}
/* run fn(ctx, t) for t in 0..count-1, spread over the helpers and this thread */
static void par_for(int count, TaskFn fn, void *ctx) {
	if (count <= 0) return;
	pool_start();
	int use = pool.n < count - 1 ? pool.n : count - 1;
	if (use <= 0 || count * 1 < 2) { for (int t = 0; t < count; t++) fn(ctx, t); return; }
	pool.fn = fn; pool.ctx = ctx; pool.count = count;
	InterlockedExchange(&pool.next, 0);
	for (int w = 0; w < use; w++) SetEvent(pool.go[w]);
	pool_run();
	WaitForMultipleObjects(use, pool.done, TRUE, INFINITE);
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
	uint8_t *hit;              /* last step, per man: enemy men whose front struck his front, side, rear */
	float *lx, *ly, *lf; int nl, capl;   /* places in the group's own frame */
	float *wx, *wy, *wf; int nw, capw;   /* places on the ground (M_WORLD) */
	float ax, ay, aa, speed, dirx, diry, press, catchup;
	int files;                 /* men in the front rank (and in the rear rank): only they step up to an enemy */
	int mode, tgt, active;
	int flow, loose, flowing;  /* engaged foot (3.4b): may press into open ground; loose: out of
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
	int *cell_start, *cell_items; int hcap; float cell;
	int *slot_g; int8_t *slot_e;   /* two contact slots per man: foe group, edge his front strikes (-1 none) */
	int *CX, *CY;              /* each man's cell when the hash was built */
	int *ST, *sorder, *sstart, *slist; int scap, sncap, slcap, nslist, sn_even, sn_odd;   /* stripes of the field (collide) */
	Rec *recs; int nrec, caprec;
} Crowd;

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
	free(G->x); free(G->y); free(G->f); free(G->tx); free(G->ty); free(G->tf); free(G->fresh); free(G->hit);
	free(G->lx); free(G->ly); free(G->lf); free(G->wx); free(G->wy); free(G->wf);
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
		G->hit = realloc(G->hit, (size_t)c * 3);
		G->cap = c;
	}
	for (int i = G->n; i < n; i++) { G->x[i] = G->ax; G->y[i] = G->ay; G->f[i] = G->aa; G->fresh[i] = 1; G->hit[i * 3] = G->hit[i * 3 + 1] = G->hit[i * 3 + 2] = 0; }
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
	while (need < c->total * 4) need *= 2;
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

static void gather(Crowd *c) {
	for (int k = 0; k < c->total; k++) {
		Group *G = &c->gs[c->mg[k]]; int i = c->mi[k];
		c->X[k] = G->x[i]; c->Y[k] = G->y[i];
		if (G->half > 0.0f) { c->HX[k] = cosf(G->f[i]) * G->half; c->HY[k] = sinf(G->f[i]) * G->half; } else c->HX[k] = c->HY[k] = 0.0f;
		c->RA[k] = G->rad; c->W[k] = G->mass; c->S[k] = (int8_t)G->side;
	}
}

static void scatter(Crowd *c) {
	for (int k = 0; k < c->total; k++) { Group *G = &c->gs[c->mg[k]]; int i = c->mi[k]; G->x[i] = c->X[k]; G->y[i] = c->Y[k]; }
}

/* the nearest man of group tgt (or of any enemy group if tgt < 0) to (px, py), within reach:
 * his place in the flat list + 1, or 0 if none */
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

/* is a man of his own side standing just before (px, py), the way (hx, hy) faces: along it
 * more than a few cm and less than ahead, and less than a man's width to either side? */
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
	int i1 = J->ti[t] + TARGET_CHUNK; if (i1 > G->n) i1 = G->n;
	{
		for (int i = J->ti[t]; i < i1; i++) {
			float tx, ty, tf;
			if (G->fresh[i]) {
				/* a new man (or his group put down somewhere new): straight at his place */
				if (G->mode == M_WORLD && i < G->nw) { G->x[i] = G->wx[i]; G->y[i] = G->wy[i]; G->f[i] = G->wf[i]; }
				else if (i < G->nl) {
					G->x[i] = G->ax + G->lx[i] * co - G->ly[i] * si; G->y[i] = G->ay + G->lx[i] * si + G->ly[i] * co;
					G->f[i] = G->aa + G->lf[i];
				} else { G->x[i] = G->ax; G->y[i] = G->ay; G->f[i] = G->aa; }
				G->fresh[i] = 0;
			}
			if (G->mode == M_WORLD && i < G->nw) { tx = G->wx[i]; ty = G->wy[i]; tf = G->wf[i]; }
			else if (G->mode == M_HOLD || (G->mode != M_WORLD && G->mode != M_FLEE && i >= G->nl)) { tx = G->x[i]; ty = G->y[i]; tf = G->f[i]; }
			else if (G->mode == M_FLEE) {
				/* away toward his own side, and clear of every enemy man near him */
				float spread = (hash01(i, G->side) - 0.5f) * 1.0f;   /* up to 30 degrees off: they scatter */
				float cs = cosf(spread), sn = sinf(spread);
				float vx = G->dirx * cs - G->diry * sn, vy = G->dirx * sn + G->diry * cs, px = G->x[i], py = G->y[i];
				float inv = 1.0f / c->cell; int mask = c->hcap - 1;
				int cx = (int)floorf(px * inv), cy = (int)floorf(py * inv);
				float ax = 0, ay = 0;
				for (int dy = -2; dy <= 2; dy++) for (int dx = -2; dx <= 2; dx++) {
					uint32_t h = cell_hash(cx + dx, cy + dy, mask);
					for (int q = c->cell_start[h]; q < c->cell_start[h + 1]; q++) {
						int k = c->cell_items[q];
						if (c->S[k] == G->side) continue;
						float ddx = px - c->X[k], ddy = py - c->Y[k], d2 = ddx * ddx + ddy * ddy;
						if (d2 > 0.0001f && d2 < 36.0f) { ax += ddx / d2; ay += ddy / d2; }
					}
				}
				vx += ax * 2.5f; vy += ay * 2.5f;
				float l = sqrtf(vx * vx + vy * vy);
				if (l > 1e-5f) { vx /= l; vy /= l; }
				float pace = G->speed * (0.85f + 0.3f * hash01(i * 3 + 1, G->side));
				tx = px + vx * pace * dt; ty = py + vy * pace * dt;
				tf = atan2f(vy, vx);
			} else {
				float lx = G->lx[i], ly = G->ly[i];
				tx = G->ax + lx * co - ly * si; ty = G->ay + lx * si + ly * co;
				tf = G->aa + G->lf[i];
				if (loose) {
					/* out of the ranks: where he is (3.4b), giving ground with his group when it is
					 * pushed (dir: the push, m/s, on the field) */
					tx = G->x[i] + G->dirx * dt; ty = G->y[i] + G->diry * dt; tf = G->f[i];
				}
				if (G->press == 0.0f && (loose || (G->flow && G->kind == 0))) {
					/* the fight pausing, or the enemy stepped away: he presses on only into open
					 * ground; in the ranks only toward an enemy well before his place (3.4b) */
					if (G->flow) flow_man(c, G, g, i, loose ? G->x[i] : tx, loose ? G->y[i] : ty, loose ? gx : cosf(tf), loose ? gy : sinf(tf), loose ? 0.0f : FLOW_MIN, &tx, &ty, &tf);
				} else if (G->press != 0.0f) {
					/* In the fight. A man with an enemy within a few paces before him steps up to
					 * him, body to body, and presses on him to his own rhythm; the rest lean in
					 * behind them the way they face. */
					float ph = (float)i * 2.3999632f, beat = 0.75f + 0.25f * sinf(c->time * 1.9f + ph);
					float qx, qy, hx = cosf(tf), hy = sinf(tf);
					if (loose) { hx = gx; hy = gy; }   /* (a loose man looks for him before the group's front) */
					int up = 0;
					int edge_man = loose || G->kind == 2 || i < G->files || (i >= G->n - G->files && i < G->nl && fabsf(G->lf[i]) > 1.5708f);   /* riders have no ranks (3.4a): any who can, rides up */
					if (loose && friend_ahead(c, G->side, g, i, G->x[i], G->y[i], gx, gy, FLOW_FILE)) edge_man = 0;   /* one of his own before him */
					int kf = edge_man ? nearest_foe(c, G->side, -1, tx, ty, G->kind == 2 ? 6.0f : 3.5f, &qx, &qy) : 0;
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
								tx = G->x[i] + (sx - G->x[i]) * 0.5f; ty = G->y[i] + (sy - G->y[i]) * 0.5f;
								up = 1;
							}
						}
					}
					if (up == 0 && G->flow && G->kind == 0) {
						/* engaged foot (3.4b): open ground before him, he walks into it; in the
						 * ranks only toward an enemy well before his place (closing two lines is
						 * the group's), loose toward any before him */
						if (flow_man(c, G, g, i, loose ? G->x[i] : tx, loose ? G->y[i] : ty, hx, hy, loose ? 0.0f : FLOW_MIN, &tx, &ty, &tf)) up = 2;
					}
					if (up == 0 && loose) up = 3;   /* loose with nobody to go for: he stands */
					if (up == 0) {
						/* the rest lean in behind the fighters; but a man of the back rank with an
						 * enemy at his back doesn't lean away from him: he stands and takes it */
						int held = 0;
						if (i >= G->n - G->files && !edge_man) {
							float bx, by;
							if (nearest_foe(c, G->side, -1, tx, ty, 1.6f, &bx, &by) && (bx - tx) * hx + (by - ty) * hy < 0.0f) held = 1;
						}
						if (!held) { float push = G->press * beat; tx += hx * push; ty += hy * push; }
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
					}
				}
			}
			if (G->fresh[i]) { G->x[i] = tx; G->y[i] = ty; G->f[i] = tf; G->fresh[i] = 0; }
			G->tx[i] = tx; G->ty[i] = ty; G->tf[i] = tf;
		}
	}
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
}

static void move(Crowd *c, float dt) {
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used) continue;
		int rider = G->kind == 2;
		float cap = (G->speed + G->catchup) * dt;
		float turn = (rider ? 1.6f : 4.0f) * dt;
		for (int i = 0; i < G->n; i++) {
			float dx = G->tx[i] - G->x[i], dy = G->ty[i] - G->y[i], d = sqrtf(dx * dx + dy * dy);
			float want = G->tf[i];
			if (d > cap && d > 1e-6f) { dx *= cap / d; dy *= cap / d; }
			G->x[i] += dx; G->y[i] += dy;
			/* a rider faces the way his horse goes; a man on foot keeps facing the enemy (4.5),
			 * unless he runs */
			float moved = sqrtf(dx * dx + dy * dy);
			if ((rider && d > 1.5f) || (G->mode == M_FLEE && moved > 0.25f * dt)) want = atan2f(dy, dx);   /* riding somewhere, not jostled near his place */
			float da = wrap_pi(want - G->f[i]);
			if (da > turn) da = turn; else if (da < -turn) da = -turn;
			G->f[i] = wrap_pi(G->f[i] + da);
		}
	}
}

/* push apart every pair of bodies that overlap; on the last pass, count the touches.
 * The field is cut into stripes two cells wide; the men of a stripe settle their pairs with each
 * other and with the next stripe. The even stripes touch disjoint men, so they run side by side;
 * then the odd ones. (The same order every time, however many helpers there are.) */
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
				if (d >= rr) continue;
				if (d < 1e-5f) {   /* on top of each other: part them by their order */
					nx = (float)((k * 7 + m * 13) % 17) - 8.0f; ny = (float)((k * 11 + m * 5) % 19) - 9.0f;
					d = sqrtf(nx * nx + ny * ny); if (d < 1e-5f) { nx = 1; ny = 0; d = 1; }
					nx /= d; ny /= d; d = 0;
				} else { nx /= d; ny /= d; }
				float over = rr - d;
				float wa = W[m] / (W[k] + W[m]), wb = 1.0f - wa;
				X[k] -= nx * over * wa; Y[k] -= ny * over * wa;
				X[m] += nx * over * wb; Y[m] += ny * over * wb;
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
		c->CX = realloc(c->CX, cp * sizeof(int)); c->CY = realloc(c->CY, cp * sizeof(int));
		c->ST = realloc(c->ST, cp * sizeof(int)); c->sorder = realloc(c->sorder, cp * sizeof(int));
		c->cap = cp;
	}
	int k = 0;
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (!G->used || (only && !G->active)) continue;
		for (int i = 0; i < G->n; i++) { c->mg[k] = g; c->mi[k] = i; k++; }
	}
}

static void step(Crowd *c, float dt) {
	int64_t pa = prof_now();
	int seek = 0;
	for (int g = 0; g < c->ng; g++) if (c->gs[g].used && (c->gs[g].mode == M_SURGE || c->gs[g].mode == M_FLEE || c->gs[g].press != 0.0f || c->gs[g].flow || c->gs[g].loose)) seek = 1;
	list_men(c, 0);
	if (seek) { gather(c); build_hash(c); }   /* (where they stood: for the nearest enemy and running clear) */
	int64_t p0 = prof_now();
	prof_t[3] += (double)(p0 - pa);
	targets(c, dt);
	int64_t p1 = prof_now();
	move(c, dt);
	bounds(c);
	/* Only bodies that can touch another are checked: groups whose ground comes within a
	 * metre of another group's, and men surging, running or riding to new places. A group
	 * standing or marching alone keeps its men apart by its own spacing. */
	for (int g = 0; g < c->ng; g++) {
		Group *G = &c->gs[g];
		if (G->used) G->active = G->mode == M_SURGE || G->mode == M_FLEE || G->mode == M_WORLD;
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
	for (int g = 0; g < c->ng; g++) { Group *G = &c->gs[g]; if (G->used && G->n > 0) memset(G->hit, 0, (size_t)G->n * 3); }
	int64_t pb = prof_now();
	list_men(c, 1);
	for (int t = 0; t < c->total * 2; t++) { c->slot_g[t] = -1; c->slot_e[t] = -1; }
	c->nrec = 0;
	if (c->total > 0) {
		gather(c);
		build_hash(c);
		int64_t p2 = prof_now();
		prof_t[4] += (double)(p2 - pb);
		stripes(c);
		for (int pass = 0; pass < 2; pass++) collide(c, pass == 1);
		prof_t[1] += (double)(prof_now() - p2);
		int64_t p3 = prof_now();
		scatter(c);
		bounds(c);
	}
	/* the touches, per group and enemy group */
	for (int m = 0; m < c->total; m++) {
		for (int s = 0; s < 2; s++) {
			int foe = c->slot_g[m * 2 + s];
			if (foe < 0) continue;
			int e = c->slot_e[m * 2 + s];
			rec_of(c, c->mg[m], foe)->touched++;         /* his group touches foe */
			if (e >= 0) rec_of(c, foe, c->mg[m])->a[e]++; /* and strikes it on edge e */
		}
	}
	prof_t[0] += (double)(p1 - p0);
	prof_t[5] += (double)(pb - p1);
	prof_t[2] += (double)(prof_now() - p0);
	c->time += dt;
}

/* ------------------------------------------------------------------ the methods */
typedef struct { double f[12]; int64_t i[12]; const float *a; int64_t an; } Args;
typedef void (*Impl)(Crowd *, Args *, void *ret);
typedef struct { const char *name, *sig; int ret; Impl fn; const char *argn[12]; } Meth;

/* group(g, side, kind, men, radius, half_length, mass): make a group, or change it */
static void m_group(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G) return;
	if (!G->used) { G->used = 1; G->catchup = 0.8f; G->tgt = -1; }
	G->side = (int)a->i[1]; G->kind = (int)a->i[2];
	G->rad = (float)a->f[4]; G->half = (float)a->f[5]; G->mass = (float)a->f[6] > 0 ? (float)a->f[6] : 1.0f;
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
	for (int i = 0; i < n; i++) { G->lx[i] = a->a[i * 3]; G->ly[i] = a->a[i * 3 + 1]; G->lf[i] = a->a[i * 3 + 2]; }
	G->nl = n;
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
}
/* place(g, [x, y, face] per man): put the men there at once */
static void m_place(Crowd *c, Args *a, void *r) {
	Group *G = grp(c, (int)a->i[0]);
	if (!G || !G->used) return;
	int n = (int)(a->an / 3); if (n > G->n) n = G->n;
	for (int i = 0; i < n; i++) { G->x[i] = a->a[i * 3]; G->y[i] = a->a[i * 3 + 1]; G->f[i] = a->a[i * 3 + 2]; G->fresh[i] = 0; }
}
/* anchors([g, x, y, angle, speed, mode, target, dir_x, dir_y, press, catchup, files] per group) */
#define ANCHOR_N 14
static void m_anchors(Crowd *c, Args *a, void *r) {
	for (int64_t q = 0; q + ANCHOR_N <= a->an; q += ANCHOR_N) {
		const float *v = a->a + q;
		Group *G = grp(c, (int)v[0]);
		if (!G || !G->used) continue;
		G->ax = v[1]; G->ay = v[2]; G->aa = v[3]; G->speed = v[4]; G->mode = (int)v[5]; G->tgt = (int)v[6];
		G->dirx = v[7]; G->diry = v[8]; G->press = v[9]; G->catchup = v[10]; G->files = (int)v[11];
		G->flow = v[12] != 0.0f; G->loose = v[13] != 0.0f;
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
	float *tmp = (float *)malloc(sizeof(float) * (size_t)n * 3);
	uint8_t *fr = (uint8_t *)malloc((size_t)n);
	if (!tmp || !fr) { free(tmp); free(fr); return; }
	for (int i = 0; i < n; i++) {
		int k = (int)a->a[i];
		if (k < 0 || k >= n) k = i;
		tmp[i * 3] = G->x[k]; tmp[i * 3 + 1] = G->y[k]; tmp[i * 3 + 2] = G->f[k]; fr[i] = G->fresh[k];
	}
	for (int i = 0; i < n; i++) { G->x[i] = tmp[i * 3]; G->y[i] = tmp[i * 3 + 1]; G->f[i] = tmp[i * 3 + 2]; G->fresh[i] = fr[i]; }
	free(tmp); free(fr);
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
		w[i] = rate[0] * G->hit[i * 3] + rate[1] * G->hit[i * 3 + 1] + rate[2] * G->hit[i * 3 + 2];
		tot += w[i]; order[i] = i; pos[i] = i;
	}
	int m = n;
	uint32_t seed = (uint32_t)(c->time * 1000.0f) * 2654435761u ^ (uint32_t)(g + 1) * 40503u;
	for (int q = 0; q < k; q++) {
		seed = seed * 1664525u + 1013904223u;
		float u01 = (float)(seed >> 8) / 16777216.0f;
		int v = -1;
		if (tot > 1e-9f) {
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
		if (files > 0) {
			int h = p;
			while (h + files < m) { order[h] = order[h + files]; pos[order[h]] = h; h += files; }
			int last0 = ((m - 1) / files) * files;   /* the back rank begins here */
			if (h >= last0) {
				for (int j = h; j < m - 1; j++) { order[j] = order[j + 1]; pos[order[j]] = j; }   /* the back rank closes along */
			} else if (h != m - 1) {
				order[h] = order[m - 1]; pos[order[h]] = h;   /* (no man behind him: the last of the back rank comes up) */
			}
		} else {
			for (int j = p; j < m - 1; j++) { order[j] = order[j + 1]; pos[order[j]] = j; }
		}
		pos[v] = -1;
		m--;
		if (tot <= 1e-9f) tot = 0.0f;   /* (a fallen man is never picked again: his share is 0, and he is out of the order) */
	}
	/* the survivors, in their new order */
	float *nx = (float *)malloc(sizeof(float) * (size_t)m * 6);
	uint8_t *nf = (uint8_t *)malloc((size_t)m * 4);
	if (nx && nf) {
		for (int j = 0; j < m; j++) {
			int o = order[j];
			nx[j * 6] = G->x[o]; nx[j * 6 + 1] = G->y[o]; nx[j * 6 + 2] = G->f[o];
			nx[j * 6 + 3] = G->tx[o]; nx[j * 6 + 4] = G->ty[o]; nx[j * 6 + 5] = G->tf[o];
			nf[j * 4] = G->fresh[o]; nf[j * 4 + 1] = G->hit[o * 3]; nf[j * 4 + 2] = G->hit[o * 3 + 1]; nf[j * 4 + 3] = G->hit[o * 3 + 2];
		}
		for (int j = 0; j < m; j++) {
			G->x[j] = nx[j * 6]; G->y[j] = nx[j * 6 + 1]; G->f[j] = nx[j * 6 + 2];
			G->tx[j] = nx[j * 6 + 3]; G->ty[j] = nx[j * 6 + 4]; G->tf[j] = nx[j * 6 + 5];
			G->fresh[j] = nf[j * 4]; G->hit[j * 3] = nf[j * 4 + 1]; G->hit[j * 3 + 1] = nf[j * 4 + 2]; G->hit[j * 3 + 2] = nf[j * 4 + 3];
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
	float *o = pfa_out(r, 9);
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
	float *o = pfa_out(r, 8);
	for (int k = 0; k < 6; k++) { o[k] = (float)(prof_t[k] * 1000.0 / (double)fq.QuadPart); prof_t[k] = 0; }
	(void)prof_n;
}

/* column(men, trail [x, y per point], frontage, rank_depth, t, seed) -> [x, y, face] per man:
 * riders in a column along the trail (ride.gd column_men: the same layout, done here for speed) */
static void m_column(Crowd *c, Args *a, void *r) {
	int n = (int)a->i[0];
	int tn = (int)(a->an / 2);
	const float *tr = a->a;
	double fr = a->f[2], rd = a->f[3], t = a->f[4], seed = a->f[5];
	if (n <= 0 || tn <= 0) { pfa_out(r, 0); return; }
	int files = n < 10 ? n : 10;
	int rows = (n + files - 1) / files;
	double *sm = (double *)malloc(sizeof(double) * (size_t)rows * 4);
	if (!sm) { pfa_out(r, 0); return; }
	/* samples(trail, rd / 2, rd, rows): back along the trail from its newest end */
	{
		int i = tn - 1, k = 0;
		double acc = 0.0, want = rd * 0.5, d0x = 1.0, d0y = 0.0;
		if (tn > 1) {
			double dx = tr[2] - tr[0], dy = tr[3] - tr[1], l = sqrt(dx * dx + dy * dy);
			if (l > 0.0) { d0x = dx / l; d0y = dy / l; } else { d0x = d0y = 0.0; }
		}
		while (k < rows) {
			if (i <= 0) {
				sm[k * 4] = tr[0] - d0x * (want - acc); sm[k * 4 + 1] = tr[1] - d0y * (want - acc);
				sm[k * 4 + 2] = d0x; sm[k * 4 + 3] = d0y;
				k++; want += rd; continue;
			}
			double sx = (double)tr[i * 2] - tr[i * 2 - 2], sy = (double)tr[i * 2 + 1] - tr[i * 2 - 1];
			double l = sqrt(sx * sx + sy * sy);
			if (l < 0.0001) { i--; continue; }
			if (acc + l >= want) {
				double w = (want - acc) / l;
				sm[k * 4] = tr[i * 2] + (tr[i * 2 - 2] - tr[i * 2]) * w; sm[k * 4 + 1] = tr[i * 2 + 1] + (tr[i * 2 - 1] - tr[i * 2 + 1]) * w;
				sm[k * 4 + 2] = sx / l; sm[k * 4 + 3] = sy / l;
				k++; want += rd;
			} else { acc += l; i--; }
		}
	}
	float *o = pfa_out(r, (int64_t)n * 3);
	for (int i = 0; i < n; i++) {
		int rr = i / files, f = i % files;
		double dx = sm[rr * 4 + 2], dy = sm[rr * 4 + 3];
		double sdx = -dy, sdy = dx;
		double swell = 1.0 + 0.5 * sin(rr * 0.17 + seed) + 0.25 * sin(rr * 0.53 + seed * 2.3);
		swell = (swell > 0.55 ? swell : 0.55) * (rr < 4 ? 1.25 : 1.0);
		double lat = ((f + 0.5) * fr - files * fr * 0.5) * swell * 1.3;
		double v1 = i * 0.7548777 + seed, v2 = i * 0.5698403 + seed * 0.37, v3 = i * 0.4142136 + seed * 0.71;
		double h1 = v1 - floor(v1) - 0.5, h2 = v2 - floor(v2) - 0.5, h3 = v3 - floor(v3);
		lat += h1 * fr * 2.0 + sin(rr * 0.06 - t * 0.35 + seed) * 4.0 + sin(rr * 0.15 - t * 0.6 + seed * 1.7) * 1.5;
		if (h3 > 0.93) lat += (lat > 0.0 ? 1.0 : (lat < 0.0 ? -1.0 : 0.0)) * fr * (1.0 + (h3 - 0.93) * 40.0);
		double along = h2 * rd * 1.3;
		double ph = i * 2.3999632 + seed;
		lat += sin(t * (0.25 + 0.2 * (h1 + 0.5)) + ph) * fr * 0.9;
		along += sin(t * (0.2 + 0.2 * (h2 + 0.5)) + ph * 1.3) * rd * 1.2;
		o[i * 3] = (float)(sm[rr * 4] + sdx * lat - dx * along);
		o[i * 3 + 1] = (float)(sm[rr * 4 + 1] + sdy * lat - dy * along);
		o[i * 3 + 2] = (float)(atan2(dy, dx) + h1 * 0.25);
	}
	free(sm);
}

static void m_count(Crowd *c, Args *a, void *r) {
	float *o = pfa_out(r, 1);
	o[0] = (float)c->total;
}

static Meth METHODS[] = {
	{ "group", "iiiifff", 0, m_group, { "g", "side", "kind", "men", "radius", "half_length", "mass" } },
	{ "slots", "ia", 0, m_slots, { "g", "places" } },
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
	{ "report", "i", 1, m_report, { "g" } },
	{ "clear", "", 0, m_clear, { 0 } },
	{ "draw", "iiiifff", 1, m_draw, { "g", "from", "to", "reverse", "side", "fade", "id_r" } },
	{ "total", "", 1, m_count, { 0 } },
	{ "prof", "", 1, m_prof, { 0 } },
	{ "world_line", "iafff", 0, m_world_line, { "g", "slots", "x", "y", "angle" } },
	{ "column", "iaffff", 1, m_column, { "men", "trail", "frontage", "rank_depth", "t", "seed" } },
};
#define NMETH (int)(sizeof(METHODS) / sizeof(METHODS[0]))

static int may_overlap(Meth *M) { return M->fn == m_draw || M->fn == m_count || M->fn == m_column; }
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
	free(c->X); free(c->Y); free(c->HX); free(c->HY); free(c->RA); free(c->W); free(c->S);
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
