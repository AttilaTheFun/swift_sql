/*
 * Loaded into x86-64 Wine (LD_PRELOAD) on Arm, where Rosetta runs it.
 *
 * Returning from a signal, Rosetta asserts that the saved vector registers still have every part it saved
 * ("xsave_header.xfeatures == kSupportedXFeatureBits", ThreadContextSignals.cpp), and ends the program where they
 * don't. Wine clears the bit of the registers' upper halves, as a processor allows, when it has stopped a thread
 * (SIGUSR1): about one run of the tests in fifteen ended so. This puts that bit back after each handler, and writes
 * the zeros that a cleared one stands for.
 *
 * No headers: this is built on Arm, whose own describe another processor. The offsets are the x86-64 Linux ABI's
 * (ucontext's floating-point pointer, the frame's xsave area) and struct sigaction is glibc's.
 */
typedef unsigned int u32;
typedef unsigned long u64;
typedef void (*handler)(int, void *, void *);
struct action {
    handler handler;
    u64 mask[16];
    int flags;
    void *restorer;
};

extern void *dlsym(void *, const char *);
#define NEXT ((void *)-1L)
#define SIGNALS 65
#define HAS_CONTEXT 4 /* SA_SIGINFO */
#define UPPER_HALVES 4 /* the upper halves of ymm0 to ymm15, 256 bytes at 576 */

static handler handlers[SIGNALS];

static unsigned char *saved_state(void *context) {
    unsigned char *state = *(unsigned char **)((char *)context + 224);
    /* FP_XSTATE_MAGIC1: there is an xsave area, not only the older 512 bytes. */
    return state && *(u32 *)(state + 464) == 0x46505853 ? state : 0;
}

static void handle(int signal, void *information, void *context) {
    unsigned char *state = saved_state(context);
    int had = state && (*(u64 *)(state + 512) & UPPER_HALVES);
    handlers[signal](signal, information, context);
    if (!had || saved_state(context) != state || (*(u64 *)(state + 512) & UPPER_HALVES))
        return;
    for (int i = 0; i < 32; i++)
        ((volatile u64 *)(state + 576))[i] = 0;
    *(u64 *)(state + 512) |= UPPER_HALVES;
}

int sigaction(int signal, const struct action *new, struct action *old) {
    static int (*next)(int, const struct action *, struct action *);
    if (!next)
        next = dlsym(NEXT, "sigaction");
    if (signal <= 0 || signal >= SIGNALS)
        return next(signal, new, old);
    handler before = handlers[signal];
    struct action wrapped;
    if (new && (new->flags & HAS_CONTEXT) && (u64)new->handler > 1 /* not SIG_DFL, SIG_IGN */) {
        wrapped = *new;
        handlers[signal] = new->handler;
        wrapped.handler = handle;
        new = &wrapped;
    }
    int status = next(signal, new, old);
    if (!status && old && old->handler == handle)
        old->handler = before;
    return status;
}
