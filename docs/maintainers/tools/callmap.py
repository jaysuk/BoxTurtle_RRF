#!/usr/bin/env python3
"""Generate the macro call map: docs/maintainers/CALL_MAP.html (interactive) and CALL_MAP.md (static).

    python docs/maintainers/tools/callmap.py            # (re)write both files
    python docs/maintainers/tools/callmap.py --stats    # print counts only

Reads every file under sys/ and macros/ (tracked or untracked), finds each `M98 P"..." <params>` call site, resolves dynamic
targets (`M98 P{var.x}`) through the variable's assignment, reconstructs the files that macros/Create System Files writes
(tpre.g, tpost.g, tfree.g, trigger<N>.g, filament-error.g, home'f.g) so their calls are attributed to them, and adds the
implicit links RRF itself makes (T -> tfree/tpre/tpost, M25/M226 -> pause.g, M24 -> resume.g, M0 -> stop.g).
Nothing is hand-maintained: re-run it after changing a call.
"""
import html
import json
import os
import re
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
OUT_HTML = os.path.join(ROOT, "docs", "maintainers", "CALL_MAP.html")
OUT_MD = os.path.join(ROOT, "docs", "maintainers", "CALL_MAP.md")

# ----------------------------------------------------------------------------- reading


def list_files():
    try:
        out = subprocess.check_output(
            ["git", "ls-files", "-co", "--exclude-standard", "sys", "macros"], cwd=ROOT, text=True)
        files = [f for f in out.splitlines() if f.strip()]
    except Exception:
        files = []
        for top in ("sys", "macros"):
            for dp, _, fns in os.walk(os.path.join(ROOT, top)):
                for fn in fns:
                    files.append(os.path.relpath(os.path.join(dp, fn), ROOT).replace("\\", "/"))
    return sorted(set(f for f in files if os.path.isfile(os.path.join(ROOT, f))))


def read_lines(path):
    with open(os.path.join(ROOT, path), encoding="utf-8", errors="replace") as fh:
        return fh.read().splitlines()


def split_comment(line):
    """(code, comment) - a ';' inside a double-quoted string does not start a comment."""
    inq = False
    for i, c in enumerate(line):
        if c == '"':
            inq = not inq
        elif c == ";" and not inq:
            return line[:i].rstrip(), line[i + 1:].strip()
    return line.rstrip(), ""


def indent_of(line):
    n = 0
    for c in line:
        if c == " ":
            n += 1
        elif c == "\t":
            n += 4
        else:
            break
    return n


def concat(s):
    """Evaluate  "lit" ^ expr ^ "lit"  into text, with expressions shown as <<expr>>."""
    out, i, n = [], 0, len(s)
    while i < n:
        c = s[i]
        if c.isspace() or c == "^":
            i += 1
        elif c == '"':
            j, buf = i + 1, ""
            while j < n:
                if s[j] == '"':
                    if j + 1 < n and s[j + 1] == '"':
                        buf += '"'
                        j += 2
                        continue
                    break
                buf += s[j]
                j += 1
            out.append(buf)
            i = j + 1
        else:
            j, depth = i, 0
            while j < n and not (s[j] == "^" and depth == 0):
                if s[j] in "[{(":
                    depth += 1
                elif s[j] in "]})":
                    depth -= 1
                j += 1
            out.append("\u2039" + s[i:j].strip() + "\u203a")
            i = j
    return "".join(out)


def scan_params(rest):
    """Split the parameter text of a call into [(letter, value)]. Values may be "str", {expr}, [list] or a bare token."""
    out, i, n = [], 0, len(rest)
    while i < n:
        if rest[i].isspace():
            i += 1
            continue
        if not rest[i].isalpha():
            i += 1
            continue
        k = rest[i]
        i += 1
        j = i
        if j < n and rest[j] == '"':
            j += 1
            while j < n:
                if rest[j] == '"':
                    if j + 1 < n and rest[j + 1] == '"':
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
        elif j < n and rest[j] in "{[":
            depth, inq = 0, False
            while j < n:
                ch = rest[j]
                if ch == '"':
                    inq = not inq
                elif not inq and ch in "{[":
                    depth += 1
                elif not inq and ch in "}]":
                    depth -= 1
                    if depth == 0:
                        j += 1
                        break
                j += 1
        else:
            while j < n and not rest[j].isspace():
                j += 1
        # a value glued to a following ^ expression:  A"text"^global.x
        while j < n and rest[j] == "^":
            j += 1
            while j < n and not rest[j].isspace():
                j += 1
        out.append((k, rest[i:j]))
        i = j
    return out


M98_RE = re.compile(r"\bM98\b\s*")


def parse_m98(code):
    """-> (target, dyn_expr, [(k, v)]) or None. target is the literal path or None when P{...}."""
    m = M98_RE.search(code)
    if not m:
        return None
    s = code[m.end():]
    pm = re.match(r'P\s*"((?:[^"]|"")*)"', s)
    if pm:
        return pm.group(1).replace('""', '"'), None, scan_params(s[pm.end():])
    pm = re.match(r"P\s*\{", s)
    if pm:
        depth, j, inq = 0, pm.end() - 1, False
        while j < len(s):
            ch = s[j]
            if ch == '"':
                inq = not inq
            elif not inq and ch == "{":
                depth += 1
            elif not inq and ch == "}":
                depth -= 1
                if depth == 0:
                    break
            j += 1
        return None, s[pm.end():j].strip(), scan_params(s[j + 1:])
    return None


# ----------------------------------------------------------------------------- per-file analysis

CTRL_RE = re.compile(r"^(if|elif|else|while)\b")


def analyse_lines(lines, want_params=True):
    """Yield one record per code line: (lineno, indent, code, comment, chain) with the enclosing control chain."""
    stack, last_if, recs = [], {}, []
    for no, raw in enumerate(lines, 1):
        code, comment = split_comment(raw)
        if not code.strip():
            recs.append((no, 0, "", comment, []))
            continue
        ind = indent_of(code)
        text = code.strip()
        while stack and stack[-1][0] >= ind:
            stack.pop()
        chain = [t for _, t in stack]
        recs.append((no, ind, text, comment, chain))
        m = CTRL_RE.match(text)
        if m:
            kw = m.group(1)
            if kw in ("if", "while"):
                last_if[ind] = text
                stack.append((ind, text))
            elif kw == "elif":
                stack.append((ind, text))
            else:
                prev = last_if.get(ind, "")
                stack.append((ind, "else  (not: " + prev + ")" if prev else "else"))
    return recs


def short(s, n=90):
    s = re.sub(r"\s+", " ", s).strip()
    return s if len(s) <= n else s[: n - 1] + "\u2026"


def find_var(lines_recs, name, before):
    """Latest assignment of var.<name> before a line number -> expression text or None."""
    expr = None
    pat1 = re.compile(r"^var\s+" + re.escape(name) + r"\s*=\s*(.*)$")
    pat2 = re.compile(r"^set\s+var\." + re.escape(name) + r"\s*=\s*(.*)$")
    for no, _, text, _, _ in lines_recs:
        if no >= before:
            break
        m = pat1.match(text) or pat2.match(text)
        if m:
            expr = m.group(1).strip()
    return expr


def header_info(lines):
    """description + documented params from the leading comment block."""
    comments = []
    for raw in lines[:60]:
        code, _ = split_comment(raw)
        if code.strip():
            break
        if raw.strip().startswith(";"):
            comments.append(raw.strip().lstrip(";").strip())
    cands, pdoc = [], {}
    for c in comments:
        c = re.sub(r"^[=*#\-\s]+|[=*#\-\s]+$", "", c)           # === banner === -> banner
        if not c or len(re.findall(r"[A-Za-z]", c)) < 3 or re.search(r"[\u2580-\u259f]", c):
            continue
        pm = re.match(r"^param\.([A-Za-z])\b\s*[:=\-]?\s*(.*)$", c)
        if pm:
            pdoc[pm.group(1)] = pm.group(2).strip()
            continue
        cands.append(c)
    desc = ""
    if cands:
        def clean(t):
            return re.sub(r"^[\w .'/()<>]*?\.g\s*[-\u2013:]\s+", "", t)
        desc = clean(cands[0])
        if len(desc.split()) < 6 and len(cands) > 1:
            nxt = clean(cands[1])
            if nxt and not nxt.lower().startswith(("param", "called")):
                desc = desc.rstrip(".:") + " - " + nxt
    return short(desc, 230), pdoc


def param_usage(lines):
    """letter -> 'required' | 'optional' | 'used'  (heuristic from exists() guards)"""
    code = "\n".join(split_comment(l)[0] for l in lines)
    res = {}
    for k in sorted(set(re.findall(r"\bparam\.([A-Za-z])\b", code))):
        if re.search(r"!\s*exists\(param\.%s\)" % k, code):
            res[k] = "guarded"
        elif re.search(r"exists\(param\.%s\)" % k, code):
            res[k] = "optional"
        else:
            res[k] = "used"
    return res


# ----------------------------------------------------------------------------- build graph


class Graph:
    def __init__(self):
        self.nodes = {}

    def add(self, nid, **kw):
        n = self.nodes.setdefault(nid, {"id": nid, "calls": [], "params": [], "tags": [], "notes": [], "entry": ""})
        n.update(kw)
        return n


def kind_group(path):
    if path.startswith("macros/"):
        name = path.split("/", 1)[1]
        pre = name.split(" - ")[0] if " - " in name else "Other"
        return "macro", "macros/ - " + pre
    if path.endswith(".example"):
        if "/Macros/" in path:
            return "template", "User hook templates (*.g.example)"
        return "template", "Config templates (*.example)"
    if path.startswith("sys/AFC/Macros/"):
        return "internal", "sys/AFC/Macros - AFC internals"
    if path.startswith("sys/AFC/"):
        return "setup", "sys/AFC - entry & setup"
    return "system", "sys - RRF system files"


GROUP_ORDER = [
    "sys - RRF system files", "sys/AFC - entry & setup", "Config templates (*.example)",
    "sys/AFC/Macros - AFC internals", "User hook templates (*.g.example)",
    "Generated by Create System Files",
    "macros/ - AFC", "macros/ - Buffer", "macros/ - Lane", "macros/ - Spool", "macros/ - Test", "macros/ - Other",
    "Not in the repo (user / runtime files)",
]

ENTRY_HINTS = {
    "sys/daemon.g": "RRF starts it at boot and restarts it 10 s after it ends (it never ends).",
    "sys/start_print.g": "Your slicer's start G-code:  M98 P\"start_print.g\" A.. B.. C.. K{initial_tool}.",
    "sys/AFC/Macros/set_temp_global.g": "The slicer's change-filament G-code (A tool, B temperature, C purge length).",
    "sys/AFC/Macros/step_through_macro.g": "Debug helper: nothing calls it in the repo; add it to a test macro by hand (A = line number).",
    "sys/stop.g": "RRF runs it for M0 (print cancelled / stopped).",
    "sys/AFC/AFC.g": "Your config.g, as its last line:  M98 P\"0:/sys/AFC/AFC.g\".",
    "sys/pause.g.example": "Template for 0:/sys/pause.g - RRF runs the real one on M25 / pause.",
    "sys/resume.g.example": "Template for 0:/sys/resume.g - RRF runs the real one on M24 / resume.",
}


def build():
    g = Graph()
    files = list_files()
    fileset = set(files)
    texts = {}
    for f in files:
        k, grp = kind_group(f)
        texts[f] = read_lines(f)
        desc, pdoc = header_info(texts[f])
        use = param_usage(texts[f]) if not f.endswith(".example") else {}
        params = []
        for letter in sorted(set(pdoc) | set(use)):
            params.append({"n": letter, "doc": pdoc.get(letter, ""), "mode": use.get(letter, "doc")})
        g.add(f, kind=k, group=grp, path=f, desc=desc, params=params, entry=ENTRY_HINTS.get(f, ""))

    def alias_of(path):
        for cand in (path + ".example", re.sub(r"\.g$", "", path) + ".example"):
            if cand in fileset:
                return cand
        return None

    def classify_ext(path):
        if path.startswith("sys/AFC/user/"):
            return "User hook", "Optional file YOU create in 0:/sys/AFC/user/ (not shipped, so AFC updates never overwrite it). Called only when it exists."
        if path.startswith("sys/AFC/Status/"):
            return "Runtime state", "Written by AFC at runtime (save_status.g / stats_save.g / spool_save_status.g / overrides_save.g). Not shipped."
        if path.startswith("spools/"):
            return "Spool record", "One file per spool, written by Spool - Create / spool_write.g. Not shipped."
        if re.search(r"(AFC_user_vars|Machine_user_vars|AFC_Unit_Count)", path):
            return "User config", "Your own copy of the matching .example file. Not shipped."
        if re.match(r"sys/(pause|resume|sleep|homeall|home[xyz]|bed|config)\.g", path):
            return "RRF system file", "A standard RRF system file you provide yourself."
        return "Not in repo", "A file this repo does not contain."

    def target_id(path, dyn=False):
        p = path
        if p.startswith("0:/"):
            p = p[3:]
        p = p.lstrip("/")
        if "/" not in p:
            p = "sys/" + p
        if p in fileset:
            return p
        if p.startswith("spools/") and "\u2039" in p:
            p = "spools/\u2039spool id\u203a.g"
        al = alias_of(p) if not dyn else None
        if al:
            g.nodes[al].setdefault("aliases", [])
            if "0:/" + p not in g.nodes[al]["aliases"]:
                g.nodes[al]["aliases"].append("0:/" + p)
            return al
        eid = "ext:" + p
        if eid not in g.nodes:
            kind, note = classify_ext(p)
            g.add(eid, kind="external", group="Not in the repo (user / runtime files)", path="0:/" + p,
                  desc=note, extkind=kind)
            if "AFC_user_vars" in p:
                g.nodes[eid]["templates"] = sorted(f for f in files if "AFC_user_vars" in f and f.endswith(".example"))
        return eid

    # ---- generated files (macros/Create System Files) -------------------------------------------------------------
    gen_nodes = {}
    csf = "macros/Create System Files"
    TRIG_KIND = [("AFC_trigger_numbers", "lane prep switch"), ("buffer_trigger_numbers[var.unit_number][0]", "buffer advance switch"),
                 ("buffer_trigger_numbers[var.unit_number][1]", "buffer trailing switch"), ("buffer_fault_triggers", "buffer fault, both switches"),
                 ("monitor_triggers", "hub / toolhead break monitor"), ("lowspool_trigger", "low-spool warning")]
    if csf in texts:
        cur = None
        echo_re = re.compile(r'\s*echo\s*(>>?)\s*(?:\{var\.filename\}|"[^"]*")\s+(.*)$')
        for no, raw in enumerate(texts[csf], 1):
            code, _ = split_comment(raw)
            m = echo_re.match(code)
            if not m:
                continue
            text = concat(re.sub(r"^var\.pad\^", "", m.group(2)))
            hm = re.match(r"; autogenerated (\S+) file", text)
            if m.group(1) == ">" and hm:
                name = hm.group(1).replace("''", "'")
                label = name
                if name.startswith("trigger"):
                    raw_name = re.sub(r"\u2039[^\u203a]*\u203a", lambda mm: mm.group(0), hm.group(1))
                    kind = next((d for k, d in TRIG_KIND if k in raw_name), "")
                    label = "trigger<N>.g (" + kind + ")" if kind else "trigger<N>.g"
                    name = "trigger<N>.g"
                cur = "gen:sys/" + label
                gen_nodes.setdefault(cur, {"label": name, "title": label, "lines": [], "first": no})
                continue
            if cur is not None and m.group(1) == ">>":
                gen_nodes[cur]["lines"].append((no, text))
        for nid, gn in gen_nodes.items():
            fname = gn["label"]
            gen_path = "0:/sys/" + gn["title"]
            entry = ""
            if fname == "tpre.g":
                entry = "RRF runs it on every tool select  T<n>  (before the tool is selected). Skipped by  T<n> P0."
            elif fname == "tpost.g":
                entry = "RRF runs it after the tool is selected. Skipped by  T<n> P0."
            elif fname == "tfree.g":
                entry = "RRF runs it when the current tool is deselected (T-1 or a change to another tool). Skipped by P0."
            elif fname.startswith("trigger"):
                entry = "RRF runs it when its M581 trigger fires (bound / paused by the files listed below)."
            elif fname == "filament-error.g":
                entry = "RRF runs it for a filament-monitor error (M591); param D = extruder number."
            elif fname == "home'f.g":
                entry = "RRF runs it for  G28 'f."
            g.add(nid, kind="generated", group="Generated by Create System Files", path=gen_path,
                  desc="Generated file " + gen_path + ", written by macros/Create System Files. Fix the generator, not the output.",
                  entry=entry, generated_from=csf)
            gtext = [t for _, t in gn["lines"]]
            recs = analyse_lines(gtext)
            for (_i, _ind, text, _com, chain), (srcno, _t) in zip(recs, gn["lines"]):
                if re.match(r"^M25\b", text):
                    g.nodes[nid]["calls"].append({
                        "to": target_id("0:/sys/pause.g"), "line": srcno, "src": csf, "args": [], "raw": "M25",
                        "cond": short(chain[-1], 80) if chain else "", "chain": chain, "via": "RRF",
                        "why": "pauses the print -> RRF runs pause.g"})
                    continue
                if "M98" not in text:
                    continue
                pm = parse_m98(text)
                if pm and pm[0]:
                    g.nodes[nid]["calls"].append({
                        "to": target_id(pm[0]), "line": srcno, "src": csf, "args": pm[2],
                        "cond": short(chain[-1], 80) if chain else "", "chain": chain, "via": "generated"})
    gen_by_label = {gn["label"]: nid for nid, gn in gen_nodes.items()}

    # ---- real M98 call sites + implicit RRF links ---------------------------------------------------------------
    for f in files:
        recs = analyse_lines(texts[f])
        tags = set()
        for no, ind, text, comment, chain in recs:
            if not text or text.startswith("echo"):
                if text.startswith("echo"):
                    continue
                continue
            cond = short(chain[-1], 80) if chain else ""
            if re.search(r"\bM98\b", text):
                pm = parse_m98(text)
                if pm:
                    tgt, dyn, args = pm
                    call = {"line": no, "args": args, "cond": cond, "chain": chain, "via": "M98"}
                    if tgt is not None:
                        call["to"] = target_id(tgt)
                    else:
                        vm = re.match(r"^var\.(\w+)$", dyn)
                        expr = find_var(recs, vm.group(1), no) if vm else None
                        pattern = concat(expr) if expr is not None else concat(dyn)
                        if "\u2039" not in pattern or pattern.startswith("0:/"):
                            pass
                        if pattern.startswith("\u2039"):
                            pattern = pattern  # fully user-configured path
                        call["dyn"] = dyn
                        call["pattern"] = pattern
                        if re.match(r"^0:/", pattern) or pattern.endswith(".g"):
                            call["to"] = target_id(pattern, dyn=True)
                        else:
                            eid = "ext:" + pattern
                            if eid not in g.nodes:
                                g.add(eid, kind="external", group="Not in the repo (user / runtime files)", path=pattern,
                                      desc="Path comes from a setting you configure: " + pattern.strip("\u2039\u203a") +
                                      ". The macro it names is yours.", extkind="User macro")
                            call["to"] = eid
                    g.nodes[f]["calls"].append(call)
                continue
            # implicit RRF event files
            def imp(to, raw, why):
                g.nodes[f]["calls"].append({"to": to, "line": no, "args": [], "raw": raw, "cond": cond, "chain": chain,
                                            "via": "RRF", "why": why})
            first = text.split()[0] if text.split() else ""
            if re.match(r"^M25\b", text) or re.match(r"^M226\b", text):
                imp(target_id("0:/sys/pause.g"), first, "pauses the print -> RRF runs pause.g")
            elif re.match(r"^M24\b", text):
                imp(target_id("0:/sys/resume.g"), first, "resumes the print -> RRF runs resume.g")
            elif re.match(r"^M0\b", text):
                imp(target_id("0:/sys/stop.g"), first, "stops the print -> RRF runs stop.g")
            elif re.match(r"^T\s*(\{|-?\d)", text) and not re.search(r"\bP0\b", text):
                steps = (("tfree.g", "deselects the current tool"),) if re.match(r"^T\s*-1\b", text) else (
                    ("tfree.g", "deselects the current tool"), ("tpre.g", "before the new tool is selected"),
                    ("tpost.g", "after the new tool is selected"))
                for lab, why in steps:
                    if lab in gen_by_label:
                        imp(gen_by_label[lab], text.split(";")[0].strip(), "tool change: " + why)
            elif re.match(r"^G28\b", text):
                if "'f" in text and "home'f.g" in gen_by_label:
                    imp(gen_by_label["home'f.g"], text, "homes the filament axis -> RRF runs home'f.g")
                else:
                    imp(target_id("0:/sys/homeall.g"), text, "homes -> RRF runs homeall.g / home<axis>.g")
            if re.match(r"^M581", text):
                tags.add("binds triggers (M581)")
            if re.match(r"^M591", text):
                tags.add("binds filament monitors (M591)")
        g.nodes[f]["tags"] = sorted(tags)

    # which file binds/removes the generated trigger files
    binders = sorted(f for f in files if "binds triggers (M581)" in g.nodes[f]["tags"])
    monitors = sorted(f for f in files if "binds filament monitors (M591)" in g.nodes[f]["tags"])
    for nid, n in g.nodes.items():
        if n.get("kind") == "generated":
            if n["path"].startswith("0:/sys/trigger"):
                n["notes"].append("Trigger bound/unbound (M581) in: " + ", ".join(binders))
            if n["path"].endswith("filament-error.g"):
                n["notes"].append("Filament monitor bound (M591) in: " + ", ".join(monitors))
        if n.get("kind") == "external" and n["path"].startswith("0:/sys/AFC/Status/"):
            base = os.path.basename(n["path"])
            n["notes"].append("Writers (echo > ...): " + ", ".join(
                f for f in files if any(base in l and "echo" in l for l in texts[f]) or
                (base in " ".join(texts[f]) and any(re.match(r"\s*echo\s*>", l) for l in texts[f]) and "save" in f or "stats_save" in f and base == "stats.g")))

    # Create System Files writes the generated nodes
    for nid, n in g.nodes.items():
        if n.get("kind") == "generated":
            g.nodes[csf]["calls"].append({"to": nid, "line": n.get("src_line", 0), "args": [], "via": "writes", "cond": "",
                                          "chain": [], "raw": "echo > " + n["path"]})
    # status-file writers for ext nodes are informational only; callers are computed below
    # ---- callers ---------------------------------------------------------------------------------------------------
    for nid, n in g.nodes.items():
        n["callers"] = []
    for nid, n in g.nodes.items():
        for c in n["calls"]:
            if c["to"] in g.nodes:
                src = c.get("src") or nid
                g.nodes[c["to"]]["callers"].append({
                    "from": nid, "line": c["line"], "args": c["args"], "cond": c.get("cond", ""), "chain": c.get("chain", []),
                    "via": c["via"], "raw": c.get("raw", ""), "src": src, "why": c.get("why", ""),
                    "pattern": c.get("pattern", "")})
    for nid, n in g.nodes.items():
        n["callees"] = sorted(set(c["to"] for c in n["calls"] if c["via"] in ("M98", "generated", "RRF")))
        n["ncallers"] = len(set(c["from"] for c in n["callers"] if c["via"] != "writes"))
        n["ncalls"] = len(set(c["to"] for c in n["calls"] if c["via"] != "writes"))
    return g, files


# ----------------------------------------------------------------------------- output helpers


def slug(s):
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")


def arg_text(args):
    return " ".join(k + v for k, v in args)


def group_nodes(g):
    groups = {}
    for nid, n in g.nodes.items():
        groups.setdefault(n["group"], []).append(nid)
    ordered = [(t, sorted(groups[t])) for t in GROUP_ORDER if t in groups]
    ordered += [(t, sorted(v)) for t, v in groups.items() if t not in GROUP_ORDER]
    return ordered


def entry_points(g):
    """Nodes nothing in the repo calls (excluding templates / externals)."""
    res = []
    for nid, n in sorted(g.nodes.items()):
        if n["kind"] in ("external", "template") and not n.get("entry"):
            continue
        callers = [c for c in n["callers"] if c["via"] != "writes"]
        if not callers:
            res.append(nid)
    return res


# ----------------------------------------------------------------------------- HTML


HTML_TMPL = r"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<title>BoxTurtle RRF - macro call map</title>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
:root{--bg:#fff;--fg:#1d2733;--mut:#667385;--line:#dfe4ea;--side:#f5f7fa;--acc:#1f6feb;--hi:#fff3bf;--code:#eef1f5;
--c-system:#b4540a;--c-setup:#7b3fb0;--c-internal:#0b7a75;--c-macro:#1f6feb;--c-template:#8a8f98;--c-generated:#a3236b;--c-external:#6b7280}
@media (prefers-color-scheme:dark){:root{--bg:#14181d;--fg:#d7dde5;--mut:#8b97a6;--line:#2a323c;--side:#1a2027;--acc:#6ea8ff;--hi:#4a3f10;--code:#232a33;
--c-system:#f0a15c;--c-setup:#c59cf0;--c-internal:#4fd1c5;--c-macro:#6ea8ff;--c-template:#9aa1ab;--c-generated:#f08cc0;--c-external:#98a2b3}}
*{box-sizing:border-box}
body{margin:0;font:14px/1.45 system-ui,Segoe UI,Roboto,sans-serif;background:var(--bg);color:var(--fg);display:flex;height:100vh;overflow:hidden}
a{color:var(--acc);text-decoration:none}a:hover{text-decoration:underline}
code,.mono{font:12.5px/1.4 ui-monospace,Consolas,Menlo,monospace}
code{background:var(--code);padding:1px 4px;border-radius:3px}
#side{width:340px;min-width:260px;background:var(--side);border-right:1px solid var(--line);display:flex;flex-direction:column}
#side header{padding:10px 12px;border-bottom:1px solid var(--line)}
#side h1{font-size:15px;margin:0 0 8px}
#q{width:100%;padding:6px 8px;border:1px solid var(--line);border-radius:6px;background:var(--bg);color:var(--fg)}
#tabs{display:flex;gap:4px;margin-top:8px}
#tabs button{flex:1;padding:4px;border:1px solid var(--line);background:var(--bg);color:var(--fg);border-radius:5px;cursor:pointer}
#tabs button.on{background:var(--acc);color:#fff;border-color:var(--acc)}
#list{overflow:auto;flex:1;padding:4px 0 40px}
#list details{border-bottom:1px solid var(--line)}
#list summary{cursor:pointer;padding:6px 12px;font-weight:600;font-size:12.5px;color:var(--mut);text-transform:none;position:sticky;top:0;background:var(--side)}
#list .it{display:flex;align-items:center;gap:6px;padding:3px 12px 3px 22px;cursor:pointer;white-space:nowrap;overflow:hidden}
#list .it:hover{background:var(--code)}#list .it.sel{background:var(--acc);color:#fff}
#list .it .nm{overflow:hidden;text-overflow:ellipsis;flex:1}
.dot{width:8px;height:8px;border-radius:50%;flex:none}
.cnt{font-size:11px;color:var(--mut);flex:none}#list .it.sel .cnt{color:#dbe7ff}
#main{flex:1;overflow:auto;padding:20px 28px 80px}
#main h2{margin:0 0 4px;font-size:20px;word-break:break-all}
.badge{display:inline-block;font-size:11px;padding:1px 7px;border-radius:10px;border:1px solid currentColor;margin-right:4px;vertical-align:middle}
.desc{margin:8px 0 14px;color:var(--fg)}
.entry{background:var(--hi);padding:6px 10px;border-radius:6px;margin:8px 0}
h3{font-size:14px;margin:22px 0 6px;border-bottom:1px solid var(--line);padding-bottom:3px}
table{border-collapse:collapse;width:100%}
th,td{text-align:left;padding:4px 8px;border-bottom:1px solid var(--line);vertical-align:top}
th{font-size:12px;color:var(--mut);font-weight:600}
td.ln{width:54px;color:var(--mut);white-space:nowrap}
.chip{display:inline-block;margin:1px 3px 1px 0;padding:0 5px;border-radius:4px;background:var(--code);font:12px ui-monospace,Consolas,monospace;white-space:normal;overflow-wrap:anywhere;max-width:100%}
table.ct{table-layout:fixed}table.ct th:nth-child(1){width:56px}table.ct th:nth-child(2){width:30%}table.ct th:nth-child(3){width:38%}table.ct td{overflow-wrap:anywhere}
.chip b{color:var(--acc)}
.cond{color:var(--mut);font-size:12px}
.via{font-size:11px;color:var(--c-generated)}
.tree ul{list-style:none;margin:0;padding-left:18px;border-left:1px dotted var(--line)}
.tree>ul{border-left:none;padding-left:0}
.tree li{margin:1px 0}
.tree .tg{cursor:pointer;display:inline-block;width:16px;color:var(--mut);user-select:none}
.tree .arg{margin-left:6px}
.tree .cyc{color:var(--mut);font-style:italic}
.muted{color:var(--mut)}
mark{background:var(--hi);color:inherit}
.note{color:var(--mut);font-size:12.5px;margin:4px 0}
.legend span{margin-right:12px;font-size:12px}
.empty{color:var(--mut);font-style:italic;padding:4px 0}
@media (max-width:800px){body{flex-direction:column;height:auto;overflow:auto}#side{width:100%;max-height:45vh}#main{overflow:visible}}
</style></head><body>
<nav id="side"><header><h1>Macro call map</h1>
<input id="q" placeholder="Filter files, params, 'A{var.tool}'..." autocomplete="off">
<div id="tabs"><button data-t="files" class="on">Files</button><button data-t="entry">Entry points</button></div>
</header><div id="list"></div></nav>
<main id="main"></main>
<script>
const D=__DATA__;
const N=D.nodes, G=D.groups, E=D.entries;
const COL={system:'--c-system',setup:'--c-setup',internal:'--c-internal',macro:'--c-macro',template:'--c-template',generated:'--c-generated',external:'--c-external'};
const KL={system:'RRF system file',setup:'AFC entry/setup',internal:'AFC internal macro',macro:'User macro (DWC)',template:'Template',generated:'Generated file',external:'Not in repo'};
const $=s=>document.querySelector(s);
const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const base=p=>p.replace(/^.*\//,'').replace(/^gen:/,'');
let tab='files', cur=null, filt='';
function dot(n){return `<span class="dot" style="background:var(${COL[n.kind]})"></span>`}
function label(id){const n=N[id];if(n.kind==='generated')return 'generated '+n.path.replace(/^0:\/sys\//,'');return n.kind==='macro'?n.path.replace(/^macros\//,''):(n.kind==='external'||n.kind==='generated')?n.path.replace(/^0:\/sys\//,''):n.path.replace(/^sys\//,'')}
function matches(id){if(!filt)return true;const n=N[id];const hay=(n.path+' '+n.desc+' '+(n.params||[]).map(p=>p.n+' '+p.doc).join(' ')+' '+n.calls.map(c=>c.to+' '+c.args.map(a=>a[0]+a[1]).join(' ')).join(' ')).toLowerCase();return filt.split(/\s+/).every(w=>hay.includes(w))}
function buildList(){
  const L=$('#list');let h='';
  if(tab==='files'){
    for(const [t,ids] of G){const v=ids.filter(matches);if(!v.length)continue;
      h+=`<details ${filt||v.includes(cur)?'open':''}><summary>${esc(t)} (${v.length})</summary>`;
      for(const id of v){const n=N[id];h+=`<div class="it ${id===cur?'sel':''}" data-id="${esc(id)}" title="${esc(n.path)}">${dot(n)}<span class="nm">${esc(label(id))}</span><span class="cnt" title="callers / callees">${n.ncallers}&darr; ${n.ncalls}&uarr;</span></div>`}
      h+='</details>'}
  }else{
    h+='<div class="note" style="padding:6px 12px">Files nothing in the repo calls: started by RRF, your slicer, config.g, or you (DWC macro buttons).</div>';
    for(const id of E.filter(matches)){const n=N[id];h+=`<div class="it ${id===cur?'sel':''}" data-id="${esc(id)}">${dot(n)}<span class="nm">${esc(label(id))}</span><span class="cnt">${n.ncalls}&uarr;</span></div>`}
  }
  L.innerHTML=h||'<div class="empty" style="padding:12px">No match</div>';
}
function args(a,toId){
  const t=toId&&N[toId];
  return a.map(([k,v])=>{const d=t&&(t.params||[]).find(p=>p.n===k);const tip=d&&d.doc?` title="${esc('param.'+k+': '+d.doc)}"`:'';const full=k+v;const vv=v.length>90?v.slice(0,88)+'\u2026':v;const tt=d&&d.doc?tip:(v.length>90?` title="${esc(full)}"`:'');return `<span class="chip"${tt}><b>${esc(k)}</b>${esc(vv)}</span>`}).join('')
}
function link(id,txt){return `<a href="#${encodeURIComponent(id)}">${esc(txt||label(id))}</a>`}
function condHtml(c){return c.cond?`<div class="cond" title="${esc((c.chain||[]).join('  ->  '))}">when <code>${esc(c.cond)}</code></div>`:''}
function callRows(n){
  const rows=n.calls.filter(c=>c.via!=='writes');if(!rows.length)return '<div class="empty">Calls nothing.</div>';
  rows.sort((a,b)=>a.line-b.line);
  let h='<table class="ct"><tr><th>line</th><th>calls</th><th>passes</th><th>condition</th></tr>';
  for(const c of rows){
    const src=c.src&&c.src!==n.id?` <span class="muted">(${esc(c.src)}:${c.line})</span>`:'';
    let tgt=link(c.to);
    if(c.pattern)tgt+=` <span class="muted mono">via ${esc(c.dyn)}</span>`;
    if(c.via==='RRF')tgt+=`<div class="via">RRF: <code>${esc(c.raw)}</code> ${esc(c.why)}</div>`;
    h+=`<tr><td class="ln">${c.src&&c.src!==n.id?'':c.line}</td><td>${tgt}${c.src&&c.src!==n.id?src:''}</td><td>${args(c.args,c.to)}</td><td>${condHtml(c)}</td></tr>`}
  return h+'</table>'}
function callerRows(n){
  const rows=n.callers.filter(c=>c.via!=='writes');if(!rows.length)return '<div class="empty">Nothing in the repo calls this file.</div>';
  rows.sort((a,b)=>a.from<b.from?-1:a.from>b.from?1:a.line-b.line);
  let h='<table class="ct"><tr><th>line</th><th>caller</th><th>passes</th><th>condition</th></tr>';
  for(const c of rows){
    let who=link(c.from);if(c.via==='RRF')who+=`<div class="via">RRF: <code>${esc(c.raw)}</code> ${esc(c.why)}</div>`;
    if(c.pattern)who+=` <span class="muted mono">via ${esc(c.pattern)}</span>`;
    h+=`<tr><td class="ln">${c.line||''}</td><td>${who}</td><td>${args(c.args,n.id)}</td><td>${condHtml(c)}</td></tr>`}
  return h+'</table>'}
function treeNode(id,edge,path){
  const n=N[id];const cyc=path.includes(id);
  const kids=n.calls.filter(c=>c.via!=='writes').map(c=>c.to).filter((v,i,a)=>a.indexOf(v)===i);
  const li=document.createElement('li');
  li.innerHTML=`<span class="tg">${kids.length&&!cyc?'&#9656;':''}</span>${dot(n)} ${link(id)}${edge?`<span class="arg">${args(edge.args,id)}</span>`:''}${edge&&edge.via==='RRF'?`<span class="via"> ${esc(edge.raw)}</span>`:''}${cyc?'<span class="cyc"> (recursion - already above)</span>':''}`;
  if(kids.length&&!cyc){
    const tg=li.querySelector('.tg');let ul=null;
    const open=()=>{if(!ul){ul=document.createElement('ul');
      const seen=new Set();
      for(const c of n.calls.filter(c=>c.via!=='writes').sort((a,b)=>a.line-b.line)){const key=c.to+'|'+args(c.args);if(seen.has(key))continue;seen.add(key);ul.appendChild(treeNode(c.to,c,path.concat(id)))}
      li.appendChild(ul);tg.innerHTML='&#9662;'}else{ul.hidden=!ul.hidden;tg.innerHTML=ul.hidden?'&#9656;':'&#9662;'}};
    tg.onclick=open;li._open=open;
  }
  return li}
function render(id){
  cur=id;const n=N[id];if(!n){$('#main').innerHTML='<p>Unknown file.</p>';return}
  let h=`<h2>${esc(n.path)}</h2><div><span class="badge" style="color:var(${COL[n.kind]})">${KL[n.kind]}${n.extkind?': '+esc(n.extkind):''}</span>`;
  (n.tags||[]).forEach(t=>h+=`<span class="badge muted">${esc(t)}</span>`);
  h+='</div>';
  if(n.aliases&&n.aliases.length)h+=`<div class="note">Your real file: ${n.aliases.map(a=>'<code>'+esc(a)+'</code>').join(', ')} (copy of this template)</div>`;
  if(n.desc)h+=`<div class="desc">${esc(n.desc)}</div>`;
  if(n.entry)h+=`<div class="entry"><b>Started by:</b> ${esc(n.entry)}</div>`;
  (n.notes||[]).forEach(t=>h+=`<div class="note">${esc(t)}</div>`);
  if(n.templates&&n.templates.length)h+=`<div class="note">Templates: ${n.templates.map(t=>link(t)).join(', ')}</div>`;
  if(n.generated_from)h+=`<div class="note">Written by ${link(n.generated_from)}</div>`;
  if(n.params&&n.params.length){
    h+='<h3>Accepts (parameters)</h3><table><tr><th>param</th><th>use</th><th>meaning</th></tr>';
    const M={guarded:'required (guarded by !exists)',optional:'optional (exists check)',used:'read',doc:'documented'};
    for(const p of n.params)h+=`<tr><td><code>${esc(p.n)}</code></td><td class="muted">${M[p.mode]||''}</td><td>${esc(p.doc)}</td></tr>`;
    h+='</table>'}
  h+=`<h3>Called by (${n.callers.filter(c=>c.via!=='writes').length})</h3>`+callerRows(n);
  h+=`<h3>Calls (${n.calls.filter(c=>c.via!=='writes').length})</h3>`+callRows(n);
  const w=n.calls.filter(c=>c.via==='writes');
  if(w.length){h+='<h3>Writes these generated files</h3><div>'+w.map(c=>link(c.to)).join(' &middot; ')+'</div>'}
  h+='<h3>Call tree below this file</h3><div class="tree" id="tr"><ul></ul></div><div class="note">Click &#9656; to expand. Chips show the parameters passed on that edge.</div>';
  $('#main').innerHTML=h;
  const tr=document.querySelector('#tr>ul');const root=treeNode(id,null,[]);
  for(const c of [...root.children]){} tr.appendChild(root);if(root._open)root._open();
  $('#main').scrollTop=0;buildList();
  const sel=document.querySelector('#list .it.sel');if(sel)sel.scrollIntoView({block:'nearest'});
}
function route(){const id=decodeURIComponent(location.hash.slice(1));if(id&&N[id])render(id);else home()}
function home(){
  cur=null;
  let h='<h2>BoxTurtle RRF - macro call map</h2><div class="desc">Every file under <code>sys/</code> and <code>macros/</code>: who calls it, what it calls, and the parameters passed at each call site. Pick a file on the left, or start from an entry point below.</div>';
  h+='<div class="legend">'+Object.keys(KL).map(k=>`<span><span class="dot" style="display:inline-block;background:var(${COL[k]})"></span> ${KL[k]}</span>`).join('')+'</div>';
  h+='<h3>How to read it</h3><ul><li><b>Called by / Calls</b> list every <code>M98</code> call site with its line number, the parameters it passes (hover a chip for the callee\'s documentation of that parameter) and the <code>if</code>/<code>while</code> condition it sits under.</li><li><b>RRF</b> rows are links RRF itself makes: <code>T</code> runs tfree/tpre/tpost, <code>M25</code>/<code>M226</code> run pause.g, <code>M24</code> resume.g, <code>M0</code> stop.g.</li><li><b>Generated</b> files (tpre.g, tfree.g, trigger&lt;N&gt;.g, filament-error.g...) are written by <i>Create System Files</i>; the calls they make are attributed to them.</li><li><code>P{var.x}</code> calls are resolved through the variable; user hooks (<code>0:/sys/AFC/user/*.g</code>) and runtime files show as <i>Not in repo</i>.</li><li>The sidebar counts are <i>callers&darr; callees&uarr;</i>.</li></ul>';
  h+='<h3>Entry points</h3><table><tr><th>file</th><th>started by</th><th>calls</th></tr>';
  for(const id of E){const n=N[id];h+=`<tr><td>${dot(n)} ${link(id,n.path)}</td><td>${esc(n.entry||'You (DWC macro button / console) - nothing in the repo calls it')}</td><td class="muted">${n.ncalls}</td></tr>`}
  h+='</table>';
  $('#main').innerHTML=h;buildList()}
$('#q').oninput=e=>{filt=e.target.value.trim().toLowerCase();buildList()};
$('#list').onclick=e=>{const it=e.target.closest('.it');if(it)location.hash='#'+encodeURIComponent(it.dataset.id)};
document.querySelectorAll('#tabs button').forEach(b=>b.onclick=()=>{tab=b.dataset.t;document.querySelectorAll('#tabs button').forEach(x=>x.classList.toggle('on',x===b));buildList()});
window.onhashchange=route;route();
</script></body></html>
"""


def write_html(g):
    nodes = {}
    for nid, n in g.nodes.items():
        nodes[nid] = {
            "id": nid, "kind": n["kind"], "path": n["path"], "desc": n.get("desc", ""), "entry": n.get("entry", ""),
            "params": n.get("params", []), "tags": n.get("tags", []), "notes": n.get("notes", []),
            "aliases": n.get("aliases", []), "templates": n.get("templates", []), "extkind": n.get("extkind", ""),
            "generated_from": n.get("generated_from", ""),
            "calls": [{"to": c["to"], "line": c["line"], "args": c["args"], "cond": c.get("cond", ""), "chain": c.get("chain", []),
                       "via": c["via"], "raw": c.get("raw", ""), "why": c.get("why", ""), "src": c.get("src", ""),
                       "dyn": c.get("dyn", ""), "pattern": c.get("pattern", "")} for c in n["calls"]],
            "callers": [{"from": c["from"], "line": c["line"], "args": c["args"], "cond": c.get("cond", ""),
                         "chain": c.get("chain", []), "via": c["via"], "raw": c.get("raw", ""), "why": c.get("why", ""),
                         "pattern": c.get("pattern", "")} for c in n["callers"]],
            "ncallers": n["ncallers"], "ncalls": n["ncalls"],
        }
    data = {"nodes": nodes, "groups": group_nodes(g), "entries": entry_points(g)}
    blob = json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")
    with open(OUT_HTML, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(HTML_TMPL.replace("__DATA__", blob))


# ----------------------------------------------------------------------------- Markdown


def md_cell(s):
    return str(s).replace("|", "\\|").replace("\n", " ")


def md_args(args):
    return " ".join("`%s%s`" % (k, v.replace("`", "'")) for k, v in args) if args else ""


def write_md(g):
    L = []
    w = L.append
    ents = entry_points(g)
    anchor = lambda nid: slug(nid)
    lab = lambda nid: g.nodes[nid]["path"]

    def ln(nid, text=None):
        return "[%s](#%s)" % (text or lab(nid), anchor(nid))

    w("# Macro call map")
    w("")
    w("_Generated by `docs/maintainers/tools/callmap.py` - do not edit by hand; re-run the script. An interactive version with search "
      "and expandable call trees is `CALL_MAP.html` next to this file._")
    w("")
    w("Every file under `sys/` and `macros/`: who calls it, what it calls, and the parameters passed at each call site.")
    w("")
    w("## How to read it")
    w("")
    w("- **Passes** = the parameters at that `M98` call site (`A{var.tool}` = parameter `A` with value `{var.tool}`).")
    w("- **When** = the innermost `if` / `elif` / `else` / `while` the call sits under (blank = unconditional).")
    w("- **RRF** rows are links RRF makes itself: `T` runs tfree/tpre/tpost, `M25`/`M226` run pause.g, `M24` resume.g, `M0` stop.g.")
    w("- **Generated** files (tpre.g, tfree.g, trigger&lt;N&gt;.g, filament-error.g) are written by *Create System Files*; the calls they make are attributed to them.")
    w("- `P{var.x}` calls are resolved through the variable. `\u2039expr\u203a` is a value only known at run time. User hooks and runtime files show under *Not in the repo*.")
    w("")
    w("## Contents")
    w("")
    w("- [Entry points](#entry-points)")
    w("- [Call trees from the entry points](#call-trees)")
    for title, ids in group_nodes(g):
        w("- **%s** (%d)" % (title, len(ids)))
        for nid in ids:
            n = g.nodes[nid]
            w("  - %s - %s" % (ln(nid, lab(nid)), md_cell(n.get("desc", ""))[:95] if n.get("desc") else ""))
    w("")
    w("## Entry points")
    w("")
    w("Files nothing in the repo calls: started by RRF, your slicer, `config.g`, or you.")
    w("")
    w("| file | started by | calls |")
    w("|---|---|---|")
    for nid in ents:
        n = g.nodes[nid]
        w("| %s | %s | %d |" % (ln(nid), md_cell(n.get("entry") or "You (DWC macro button / console)"), n["ncalls"]))
    w("")
    w("## Call trees")
    w("")
    w("Each file's subtree is expanded the first time it appears; later appearances say `see above`. Parameters are shown after the arrow.")
    w("")
    expanded = set()

    def tree(nid, edge, depth, path):
        n = g.nodes[nid]
        pad = "  " * depth
        extra = ""
        if edge:
            if edge["via"] == "RRF":
                extra = " &larr; RRF `%s`" % edge.get("raw", "")
            elif edge.get("args"):
                extra = " &larr; " + md_args(edge["args"])
        if nid in path:
            w("%s- %s%s _(recursion)_" % (pad, ln(nid), extra))
            return
        kids = []
        seen = set()
        for c in sorted(n["calls"], key=lambda c: c["line"]):
            if c["via"] == "writes":
                continue
            key = (c["to"], arg_text(c["args"]), c.get("raw", ""))
            if key in seen:
                continue
            seen.add(key)
            kids.append(c)
        if nid in expanded and kids:
            w("%s- %s%s _(see above)_" % (pad, ln(nid), extra))
            return
        w("%s- %s%s" % (pad, ln(nid), extra))
        expanded.add(nid)
        for c in kids:
            tree(c["to"], c, depth + 1, path + [nid])

    for nid in ents:
        tree(nid, None, 0, [])
    w("")
    w("## File reference")
    for title, ids in group_nodes(g):
        w("")
        w("### %s" % title)
        for nid in ids:
            n = g.nodes[nid]
            w("")
            w('<a id="%s"></a>' % anchor(nid))
            w("#### `%s`" % n["path"])
            w("")
            meta = [n["kind"] if n["kind"] != "external" else "not in repo: " + n.get("extkind", "")] + n.get("tags", [])
            w("_%s_" % "; ".join(meta))
            w("")
            if n.get("desc"):
                w(n["desc"])
                w("")
            if n.get("entry"):
                w("**Started by:** %s" % n["entry"])
                w("")
            if n.get("aliases"):
                w("**Your real file:** %s (copy of this template)" % ", ".join("`%s`" % a for a in n["aliases"]))
                w("")
            for t in n.get("notes", []):
                w("_%s_" % t)
                w("")
            if n.get("templates"):
                w("**Templates:** " + ", ".join(ln(t) for t in n["templates"]))
                w("")
            if n.get("generated_from"):
                w("**Written by:** " + ln(n["generated_from"]))
                w("")
            if n.get("params"):
                w("**Accepts:**")
                w("")
                w("| param | use | meaning |")
                w("|---|---|---|")
                M = {"guarded": "required (!exists guard)", "optional": "optional", "used": "read", "doc": "documented"}
                for p in n["params"]:
                    w("| `%s` | %s | %s |" % (p["n"], M.get(p["mode"], ""), md_cell(p["doc"])))
                w("")
            callers = [c for c in n["callers"] if c["via"] != "writes"]
            w("**Called by (%d):**" % len(callers))
            w("")
            if callers:
                w("| caller | line | passes | when |")
                w("|---|---|---|---|")
                for c in sorted(callers, key=lambda c: (c["from"], c["line"])):
                    who = ln(c["from"])
                    if c["via"] == "RRF":
                        who += " (RRF: `%s`)" % c["raw"]
                    w("| %s | %s | %s | %s |" % (who, c["line"] or "", md_cell(md_args(c["args"])), md_cell("`%s`" % c["cond"]) if c["cond"] else ""))
            else:
                w("_Nothing in the repo calls this file._")
            w("")
            calls = [c for c in n["calls"] if c["via"] != "writes"]
            w("**Calls (%d):**" % len(calls))
            w("")
            if calls:
                w("| line | callee | passes | when |")
                w("|---|---|---|---|")
                for c in sorted(calls, key=lambda c: c["line"]):
                    to = ln(c["to"])
                    if c["via"] == "RRF":
                        to += " (RRF: `%s`)" % c["raw"]
                    if c.get("pattern"):
                        to += " via `%s`" % c["dyn"]
                    srcn = " (%s)" % c["src"] if c.get("src") and c["src"] != nid else ""
                    w("| %s | %s%s | %s | %s |" % (c["line"], to, srcn, md_cell(md_args(c["args"])), md_cell("`%s`" % c["cond"]) if c["cond"] else ""))
            else:
                w("_Calls nothing._")
            wr = [c for c in n["calls"] if c["via"] == "writes"]
            if wr:
                w("")
                w("**Writes:** " + ", ".join(ln(c["to"]) for c in wr))
    with open(OUT_MD, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(L) + "\n")


def main():
    g, files = build()
    if "--stats" in sys.argv:
        edges = sum(1 for n in g.nodes.values() for c in n["calls"] if c["via"] == "M98")
        print("files", len(files), "nodes", len(g.nodes), "M98 edges", edges)
        for nid, n in sorted(g.nodes.items()):
            if n["kind"] in ("generated", "external"):
                print(" ", nid, "->", [c["to"] for c in n["calls"]][:6])
        print("entry points:", entry_points(g))
        return
    write_html(g)
    write_md(g)
    print("wrote", OUT_HTML)
    print("wrote", OUT_MD)


if __name__ == "__main__":
    main()
