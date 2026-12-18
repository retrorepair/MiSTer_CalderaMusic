"""bpwin.py CAP REF RATE : per-0.5 s window exact alignment of a capture against a reference."""
import sys
import numpy as np
c = np.frombuffer(open(sys.argv[1], "rb").read(), "<i4"); c = c[: len(c) // 2 * 2].reshape(-1, 2)
r = np.frombuffer(open(sys.argv[2], "rb").read(), "<i4"); r = r[: len(r) // 2 * 2].reshape(-1, 2)
rate = int(sys.argv[3]); rl = r[:, 0]

def find(sig):
    for i in np.nonzero(rl == sig[0, 0])[0]:
        if i + len(sig) <= len(r) and np.array_equal(r[i: i + len(sig)], sig):
            return i
    return None

half = rate // 2
for t in np.arange(0.0, len(c) / rate, 0.5):
    a = int(t * rate); w = c[a: a + 256]
    if len(w) < 256:
        break
    if not np.any(w):
        print("%5.1fs silence" % t); continue
    i = find(w)
    if i is None:
        print("%5.1fs no exact match (|max| %.3f FS)" % (t, np.abs(w).max() / 2**31)); continue
    n = min(half, len(c) - a, len(r) - i)
    ex = np.all(c[a: a + n] == r[i: i + n], axis=1).mean()
    print("%5.1fs off=%d exact_next_0.5s=%.4f" % (t, i - a, ex))
