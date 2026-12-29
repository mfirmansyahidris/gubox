"""Makes the voice model listen to one voice for 1.6 seconds instead of three for 10.

Usage: shrink.py <wespeaker_v2.mlmodelc> <output.mlmodelc>
The weights stay the same; only the sizes in time and the number of voices change.
"""
import re, shutil, sys, os
src, out = sys.argv[1:3]
FRAMES = 160                       # 10 ms each; halved three times by the network
SAMPLES = 400 + (FRAMES - 1) * 160
shutil.copytree(src, out)
p = os.path.join(out, "model.mil")
t = open(p).read()

def swap(old, new, count=1):
    global t
    assert t.count(old) == count, (old, t.count(old))
    t = t.replace(old, new)

# The pieces of 25 ms the sound is cut into: keep the first ones, drop the rest.
m = re.search(r"\(axis = \w+, values = \(([^)]*)\)\)", t[t.index("= stack("):])
pieces = m.group(1).split(", ")
assert len(pieces) == 998
t = t.replace(m.group(1), ", ".join(pieces[:FRAMES]))
gone = "|".join(map(re.escape, pieces[FRAMES:]))
t = "\n".join(l for l in t.split("\n") if not re.match(rf"\s*tensor<[^>]*> (?:{gone})(?:_begin_0|_end_0|_end_mask_0)? = ", l))

# Sizes in the types: time, then the number of voices.
sizes = {"998": FRAMES, "499": FRAMES // 2, "250": FRAMES // 4, "125": FRAMES // 8, "589": FRAMES, "160000": SAMPLES}
def resize(m):
    dims = m.group(2).split(", ")
    dims = [str(sizes.get(d, d)) for d in dims]
    if dims[0] == "3" and len(dims) > 1: dims[0] = "1"
    if len(dims) == 3 and dims[1] == "3" and dims[2] == str(SAMPLES): dims[1] = "1"
    return f"{m.group(1)}[{', '.join(dims)}]>"
t = re.sub(r"(tensor<fp32, )\[([0-9, ]+)\]>", resize, t)
swap("([1, 160000])", f"([1, {SAMPLES}])")
swap("([998, 400])", f"([{FRAMES}, 400])")
swap("([1, 2560, 125])", f"([1, 2560, {FRAMES // 8}])")
swap("([3, 1, 125])", f"([1, 1, {FRAMES // 8}])")
swap("(0x1.b2a2a4p-3)", "(0x1p-3)")
open(p, "w").write(t)

# The same sizes in the description Core ML checks the input and output against.
def varint(n):
    b = b""
    while n > 127: b += bytes([n & 127 | 128]); n >>= 7
    return b + bytes([n])
def dims(*n): return b"".join(varint(x) for x in n)
p = os.path.join(out, "coremldata.bin")
d = open(p, "rb").read()
for old, new in ((dims(3, 160000), dims(1, SAMPLES)), (dims(3, 589), dims(1, FRAMES)), (dims(3, 256), dims(1, 256))):
    assert d.count(old) == 1 and len(old) == len(new), (old, d.count(old))
    d = d.replace(old, new)
open(p, "wb").write(d)
p = os.path.join(out, "metadata.json")
s = open(p).read()
for a, b in (("3 × 256", "1 × 256"), ("[3, 256]", "[1, 256]"), ("3 × 160000", f"1 × {SAMPLES}"), ("[3, 160000]", f"[1, {SAMPLES}]"), ("3 × 589", f"1 × {FRAMES}"), ("[3, 589]", f"[1, {FRAMES}]")): s = s.replace(a, b)
open(p, "w").write(s)
print("samples", SAMPLES)
