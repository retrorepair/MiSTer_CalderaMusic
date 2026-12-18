"""bpcompare.py CAP.raw REF.raw  -- both interleaved stereo s32le.
Finds where the capture's audio sits in the reference and checks bit-exactness."""
import sys
import numpy as np

cap = np.frombuffer(open(sys.argv[1], "rb").read(), "<i4")
cap = cap[: len(cap) // 2 * 2].reshape(-1, 2)
ref = np.frombuffer(open(sys.argv[2], "rb").read(), "<i4")
ref = ref[: len(ref) // 2 * 2].reshape(-1, 2)

nz = np.nonzero(np.any(cap != 0, axis=1))[0]
if not len(nz):
    sys.exit("capture is all zero")
c0 = nz[0]
print(f"capture: {len(cap)} frames, audio starts at frame {c0}; reference: {len(ref)} frames")

# Locate a probe window from the capture inside the reference (exact search on a
# distinctive 64-frame signature, then verify the whole overlap).
probe_at = c0 + 44100  # 1 s into the audio, past any fade-in
sig = cap[probe_at: probe_at + 64]
hits = []
L = ref[:, 0]
cand = np.nonzero(L == sig[0, 0])[0]
for i in cand:
    if i + 64 <= len(ref) and np.array_equal(ref[i: i + 64], sig):
        hits.append(i)
if not hits:
    # not exact: report the best correlation offset and the error size
    a = cap[probe_at: probe_at + 8192, 0].astype(np.float64)
    b = ref[:, 0].astype(np.float64)
    corr = np.correlate(b[: min(len(b), 44100 * 20)], a, "valid")
    k = int(np.argmax(corr))
    d = ref[k: k + 8192, 0].astype(np.int64) - cap[probe_at: probe_at + 8192, 0]
    print(f"NOT bit-exact. best offset {k}; max |diff| = {np.abs(d).max()} "
          f"(= {np.abs(d).max() / 2**31:.3e} FS), rms diff {np.sqrt((d.astype(float)**2).mean()):.1f}")
    sys.exit(1)
off = hits[0] - probe_at  # ref index = cap index + off
s = max(c0 + 4410, -off)  # skip the first 100 ms (start ramp, if any)
e = min(len(cap), len(ref) - off)
seg_c, seg_r = cap[s:e], ref[s + off: e + off]
eq = np.all(seg_c == seg_r, axis=1)
print(f"aligned: ref = cap + {off}; compared {e - s} frames ({(e - s) / 44100:.1f} s @44.1k-equiv)")
print(f"bit-exact frames: {eq.sum()} / {len(eq)}  -> {'BIT-PERFECT' if eq.all() else 'MISMATCH'}")
if not eq.all():
    bad = np.nonzero(~eq)[0]
    print("first mismatches at", bad[:10] + s)
# bit depth actually carried
lowbits = np.bitwise_or.reduce(seg_c.ravel().astype(np.uint32) & 0xFF)
print(f"low byte used: {hex(int(lowbits))}  (0x0 => <=24-bit content in the 32-bit word)")
