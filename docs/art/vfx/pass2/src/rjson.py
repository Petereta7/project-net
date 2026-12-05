"""Load / save recipe.json with one field per line and compact values (readable diffs)."""
import json, sys
def dump(r, path):
    out = ["{"]
    out.append('  "meta": ' + json.dumps(r["meta"], indent=4).replace("\n", "\n  ") + ",")
    effs = [k for k in r if k != "meta"]
    for ei, e in enumerate(effs):
        out.append(f'  "{e}": {{')
        extra = [k for k in r[e] if k != "layers"]
        for k in extra:
            out.append(f'    "{k}": {json.dumps(r[e][k])},')
        out.append('    "layers": [')
        for li, L in enumerate(r[e]["layers"]):
            out.append("      {")
            ks = list(L)
            for ki, k in enumerate(ks):
                out.append(f'        "{k}": {json.dumps(L[k])}' + ("," if ki < len(ks) - 1 else ""))
            out.append("      }" + ("," if li < len(r[e]["layers"]) - 1 else ""))
        out.append("    ]")
        out.append("  }" + ("," if ei < len(effs) - 1 else ""))
    out.append("}")
    open(path, "w").write("\n".join(out) + "\n")
def load(path):
    return json.load(open(path))
