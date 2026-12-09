"""Compose a netfilm cue: the Ribbon v2 block (inlined) + fx_spike.luau with the take's knobs."""
import os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
RIB = r"C:\Users\Ahmet\.claude\skills\vfx-designer\scripts\luau\net\Ribbon.luau"
def make(scale=1.0, ribbon_len=0.22, rot_sign=1, no_art=False, fwd=0.0, ribbon_tex="trail"):
    r = open(RIB, encoding="utf-8").read()
    r = r.replace("--!strict", "").replace("export type", "type")
    r = re.sub(r"\nreturn Ribbon\s*$", "\n", r)
    fx = open(os.path.join(HERE, "fx_spike.luau"), encoding="utf-8").read()
    fx = fx.replace("__SCALE__", repr(scale)).replace("__RIBBON_LEN__", repr(ribbon_len)).replace("__ROT_SIGN__", str(rot_sign)).replace("__NO_ART__", "true" if no_art else "false").replace("__FWD__", repr(fwd)).replace("__RIBBON_TEX__", repr(ribbon_tex).replace("'", '"'))
    return "local Ribbon = (function()\n" + r + "\nreturn Ribbon\nend)()\n" + fx
if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
    kw = dict(a.split("=") for a in sys.argv[2:])
    src = make(float(kw.get("scale", 1)), float(kw.get("len", 0.22)), int(kw.get("rot", 1)), kw.get("art", "1") == "0", float(kw.get("fwd", 0)), kw.get("tex", "trail"))
    open(out, "w", encoding="utf-8").write(src)
    print(out, len(src), "chars")
