"""Photo translator test kit: which models read and translate your photos best?

  bash kit download     fetch the models (about 15 GB, once)
  bash kit check        quick self-test on made-up signs
  bash kit run          read and translate everything in photos/
  bash kit judge        score the results in your browser without seeing model names
  bash kit report       winners for each language
  bash kit runes "..."  turn runes into letters
"""
import hashlib, json, os, re, shutil, socket, subprocess, sys, time, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent
MODELS, PHOTOS, OUT = ROOT / "models", ROOT / "photos", ROOT / "results"
IMG = {".jpg", ".jpeg", ".png", ".webp", ".heic", ".heif", ".tif", ".tiff", ".bmp"}

# paddle / tess = reader codes, hy = name for Hy-MT2, tg = (name, code) for TranslateGemma, mad = MADLAD.
# Old Norse goes through Icelandic, its closest living relative.
LANGS = {
    "spanish": dict(paddle="es", tess="spa", hy=1, tg=("Spanish", "es"), mad=1),
    "german": dict(paddle="de", tess="deu", hy=1, tg=("German", "de"), mad=1),
    "french": dict(paddle="fr", tess="fra", hy=1, tg=("French", "fr"), mad=1),
    "latin": dict(paddle="la", tess="lat", tg=("Latin", "la"), mad=1),
    "russian": dict(paddle="ru", tess="rus", hy=1, tg=("Russian", "ru"), mad=1),
    "old-norse": dict(paddle="is", tess="isl", tg=("Icelandic", "is"), mad=1),
    "egyptian": dict(akhet=1),
    "greek": dict(paddle="el", tess="ell", tg=("Greek", "el"), mad=1),
    "ancient-greek": dict(paddle="el", tess="grc", tg=("Greek", "el"), mad=1),
    "hebrew": dict(tess="heb", hy=1, tg=("Hebrew", "he"), mad=1),
    "chinese": dict(paddle="ch", tess="chi_sim", hy=1, tg=("Chinese", "zh-Hans"), mad=1, tight=1),
    "japanese": dict(paddle="japan", tess="jpn", hy=1, tg=("Japanese", "ja"), mad=1, tight=1),
    "korean": dict(paddle="korean", tess="kor", hy=1, tg=("Korean", "ko"), mad=1),
    "hindi": dict(paddle="hi", tess="hin", hy=1, tg=("Hindi", "hi"), mad=1),
}
READERS = {"paddle": "PaddleOCR", "tess": "Tesseract", "akhet": "akhet"}
TRANSLATORS = {
    "hy-1.8b": dict(name="Hy-MT2 1.8B", needs="hy", phone=True, gb=1.13, repo="tencent/Hy-MT2-1.8B-GGUF", file="Hy-MT2-1.8B-Q4_K_M.gguf"),
    "tgemma-4b": dict(name="TranslateGemma 4B", needs="tg", phone=True, gb=2.49, repo="42ailab/TranslateGemma-4B-GGUF", file="translategemma-4b-it-Q4_K_M.gguf"),
    "madlad-3b": dict(name="MADLAD-400 3B", needs="mad", phone=True, gb=2.98, repo="Nextcloud-AI/madlad400-3b-mt-ct2-int8", file="model.bin"),
    "akhet": dict(name="akhet", needs="akhet", phone=True, gb=3.43, repo="mxmgolyadkin/akhet", file="nllb/config.json"),
    "hy-7b": dict(name="Hy-MT2 7B (Mac only)", needs="hy", phone=False, gb=4.62, repo="tencent/Hy-MT2-7B-GGUF", file="*Q4_K_M.gguf"),
}


def load(p, default=None):
    try:
        return json.loads(Path(p).read_text("utf-8"))
    except FileNotFoundError:
        return default


def save(p, data):
    p = Path(p); p.parent.mkdir(parents=True, exist_ok=True)
    t = p.with_suffix(".tmp"); t.write_text(json.dumps(data, ensure_ascii=False, indent=1), "utf-8"); t.replace(p)


def model_path(key):
    hits = sorted((MODELS / key).glob(TRANSLATORS[key]["file"]))
    return hits[0] if hits else None


# ---------- items to test ----------
def items(photos=PHOTOS, phrases=True):
    out = []
    for lang in LANGS:
        d = photos / lang
        for p in sorted(d.iterdir()) if d.is_dir() else []:
            if p.suffix.lower() not in IMG:
                continue
            it = dict(id=f"{lang}/{p.name}", lang=lang, kind="photo", path=str(p))
            side = p.with_suffix(".txt")          # optional: true text, a line with ---, true meaning
            if side.exists():
                a, _, b = side.read_text("utf-8").partition("---")
                it["truth"], it["ref"] = a.strip(), b.strip()
            out.append(it)
    if phrases:
        for lang, rows in load(ROOT / "phrases.json").items():
            out += [dict(id=f"{lang}/phrase-{i+1}", lang=lang, kind="phrase", truth=t, ref=r) for i, (t, r) in enumerate(rows)]
    return out


def jpeg(path, out):
    """Upright JPEG copy, so HEIC photos work everywhere. The original is never changed."""
    from PIL import Image, ImageOps
    try:
        import pillow_heif; pillow_heif.register_heif_opener()
    except ImportError:
        pass
    p = Path(path); tag = hashlib.sha1(f"{p}{p.stat().st_mtime_ns}{p.stat().st_size}".encode()).hexdigest()[:16]
    dst = out / "images" / f"{tag}.jpg"
    if not dst.exists():
        dst.parent.mkdir(parents=True, exist_ok=True)
        im = ImageOps.exif_transpose(Image.open(p)).convert("RGB"); im.thumbnail((3200, 3200)); im.save(dst, quality=92)
    return dst


# ---------- grouping lines into sentences ----------
def group(lines, tight=False):
    """lines: [{t, s, b:[x0,y0,x1,y1]}] -> paragraphs. Joins stacked lines of similar size that overlap sideways."""
    groups = []
    for l in sorted(lines, key=lambda l: (l["b"][1], l["b"][0])):
        x0, y0, x1, y1 = l["b"]; h = y1 - y0; vertical = h > 2 * (x1 - x0) and len(l["t"]) > 1
        best = None
        for g in groups:
            X0, Y0, X1, Y1 = g["last"]; H = Y1 - Y0
            if vertical or g["v"]:
                continue
            over = min(x1, X1) - max(x0, X0)
            if over > .4 * min(x1 - x0, X1 - X0) and -.5 * h < y0 - Y1 < .7 * min(h, H) and .65 < h / max(H, 1) < 1.5:
                best = g
        if best:
            best["t"].append(l["t"]); best["last"] = l["b"]
        else:
            groups.append(dict(t=[l["t"]], last=l["b"], v=vertical))
    return [join(g["t"], tight) for g in groups]


def join(parts, tight):
    out = ""
    for p in parts:
        p = p.strip()
        if out.endswith("-") and p[:1].islower():
            out = out[:-1] + p
        else:
            out += ("" if tight or not out else " ") + p
    return out


# ---------- readers (each runs in its own process) ----------
def read_paddle(todo, out, done):
    os.environ.setdefault("PADDLE_PDX_DISABLE_MODEL_SOURCE_CHECK", "True")
    from paddleocr import PaddleOCR
    engines = {}
    for it in todo:
        code = LANGS[it["lang"]].get("paddle")
        if not code:
            continue
        if code not in engines:
            engines.clear()                       # one model in memory at a time
            engines[code] = PaddleOCR(lang=code, use_doc_orientation_classify=False, use_doc_unwarping=False, use_textline_orientation=False)
        t = time.time(); lines = []
        for r in engines[code].predict(str(jpeg(it["path"], out))):
            for txt, s, box in zip(r["rec_texts"], r["rec_scores"], r["rec_boxes"]):
                if txt.strip() and s > .3:
                    lines.append(dict(t=txt, s=round(float(s), 3), b=[int(v) for v in box]))
        done(it, dict(lines=lines, sec=time.time() - t))


def read_tess(todo, out, done):
    have = set(subprocess.run(["tesseract", "--list-langs"], capture_output=True, text=True).stdout.split())
    for it in todo:
        code = LANGS[it["lang"]].get("tess")
        if not code:
            continue
        if code not in have:
            print(f"  Tesseract has no '{code}' data, skipping {it['id']}"); continue
        t = time.time()
        tight, best = LANGS[it["lang"]].get("tight"), []
        for mode in ("11", "3"):                  # scattered signs, then full pages; keep whichever reads more
            r = subprocess.run(["tesseract", str(jpeg(it["path"], out)), "-", "-l", code, "--psm", mode, "tsv"], capture_output=True, text=True, encoding="utf-8")
            if r.returncode:
                raise RuntimeError(r.stderr.strip()[:300])
            rows = {}
            for ln in r.stdout.splitlines()[1:]:
                c = ln.split("\t")
                if len(c) == 12 and c[0] == "5" and c[11].strip() and float(c[10]) > 30:
                    x, y, w, h = map(int, c[6:10]); rows.setdefault(tuple(c[2:5]), []).append((c[11], float(c[10]), x, y, x + w, y + h))
            lines = [dict(t=("" if tight else " ").join(w[0] for w in ws), s=round(sum(w[1] for w in ws) / len(ws) / 100, 3),
                          b=[min(w[2] for w in ws), min(w[3] for w in ws), max(w[4] for w in ws), max(w[5] for w in ws)]) for ws in rows.values()]
            if sum(l["s"] ** 2 * len(l["t"]) for l in lines) > sum(l["s"] ** 2 * len(l["t"]) for l in best):
                best = lines
        lines = best
        done(it, dict(lines=lines, sec=time.time() - t))


def read_akhet(todo, out, done):
    todo = [it for it in todo if LANGS[it["lang"]].get("akhet")]
    if not todo:
        return
    from akhet import Akhet, text_blocks
    ocr = Akhet(str(MODELS / "akhet"), device="cpu")
    for it in todo:
        t = time.time(); src = jpeg(it["path"], out); page = ocr(str(src))
        marked = src.with_name(src.stem + "-signs.jpg"); page.draw(str(src)).convert("RGB").save(marked)
        done(it, dict(groups=[b.hieroglyphs for b in text_blocks(page) if b.hieroglyphs], marked=marked.name, sec=time.time() - t))


# ---------- translators (each runs in its own process) ----------
def llama(path, work):
    exe = shutil.which("llama-server")
    cmd = [exe] if exe else [shutil.which("llama") or sys.exit("llama.cpp is missing. Run: bash setup.sh"), "serve"]
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]
    log = open(OUT / "llama.log", "w")
    p = subprocess.Popen(cmd + ["-m", str(path), "--host", "127.0.0.1", "--port", str(port), "-c", "4096", "-ngl", "99", "--jinja"], stdout=log, stderr=log)

    def post(route, body):
        r = urllib.request.Request(f"http://127.0.0.1:{port}{route}", json.dumps(body).encode(), {"Content-Type": "application/json"})
        return json.loads(urllib.request.urlopen(r, timeout=300).read())
    try:
        for _ in range(360):
            if p.poll() is not None:
                raise RuntimeError("llama.cpp could not load the model. Details are in results/llama.log")
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=2); break
            except OSError:
                time.sleep(.5)
        else:
            raise RuntimeError("llama.cpp took too long to start. Details are in results/llama.log")
        work(post)
    finally:
        p.terminate()
        try:
            p.wait(10)
        except subprocess.TimeoutExpired:
            p.kill()


def run_hy(key, todo, emit):
    def work(post):
        def tr(text, it):
            r = post("/v1/chat/completions", dict(messages=[dict(role="user", content=f"Translate the following segment into English, without additional explanation.\n\n{text}")],
                                                  temperature=0, repeat_penalty=1.05, max_tokens=600))
            return r["choices"][0]["message"]["content"]
        emit(todo, tr)
    llama(model_path(key), work)


def run_tgemma(key, todo, emit):
    def work(post):
        def tr(text, it):
            n, c = LANGS[it["lang"]]["tg"]
            p = (f"You are a professional {n} ({c}) to English (en) translator. Your goal is to accurately convey the meaning and nuances of the original {n} text "
                 f"while adhering to English grammar, vocabulary, and cultural sensitivities.\nProduce only the English translation, without any additional explanations or commentary. "
                 f"Please translate the following {n} text into English:\n\n\n{text}")
            return post("/completion", dict(prompt=f"<start_of_turn>user\n{p}<end_of_turn>\n<start_of_turn>model\n", temperature=0, n_predict=600, stop=["<end_of_turn>"]))["content"]
        emit(todo, tr)
    llama(model_path(key), work)


def run_madlad(key, todo, emit):
    import ctranslate2, sentencepiece
    d = MODELS / key
    sp = sentencepiece.SentencePieceProcessor(model_file=str(d / "spiece.model"))
    m = ctranslate2.Translator(str(d), device="cpu", compute_type="int8", intra_threads=4)

    def tr(text, it):
        toks = sp.encode(f"<2en> {' '.join(text.split())}", out_type=str) + ["</s>"]
        r = m.translate_batch([toks], beam_size=4, max_decoding_length=min(400, 3 * len(toks) + 30), no_repeat_ngram_size=6)
        return sp.decode(r[0].hypotheses[0])
    emit(todo, tr)


def run_akhet(key, todo, emit):
    from akhet import Translator
    m = Translator(str(MODELS / "akhet" / "nllb"), device="cpu", max_length=512)

    def tr(text, it):
        mid = m.run(text, "hieroglyphs", "transliteration")
        return f"{m.run(mid, 'transliteration', 'en')}  [{mid}]"
    emit(todo, tr)


RUN = {"hy-1.8b": run_hy, "hy-7b": run_hy, "tgemma-4b": run_tgemma, "madlad-3b": run_madlad, "akhet": run_akhet}


# ---------- stages ----------
def source(it, reads):
    """What the translators get: the true text when we have it, else the first reader that found something."""
    if it.get("truth"):
        return [" ".join(p.split()) for p in it["truth"].split("\n\n") if p.strip()]
    for r in READERS:
        v = reads.get(it["id"], {}).get(r)
        if v and v["groups"]:
            return v["groups"]
    return []


def fingerprint(it):
    s = Path(it["path"]).stat() if it.get("path") else None
    return f"{s.st_mtime_ns}-{s.st_size}" if s else "phrase"


def stage(which, out, photos, phrases):
    """Runs inside a child process: one reader or one translator."""
    kind, key = which.split(":"); its = items(photos, phrases)
    if kind == "read":
        f = out / "reads" / f"{key}.json"; db = load(f, {})
        todo = [i for i in its if i["kind"] == "photo" and db.get(i["id"], {}).get("fp") != fingerprint(i)]

        def done(it, r):
            r.setdefault("groups", None)
            if r["groups"] is None:
                r["groups"] = group(r["lines"], LANGS[it["lang"]].get("tight"))
            r["fp"] = fingerprint(it); r["sec"] = round(r["sec"], 2); db[it["id"]] = r; save(f, db)
            print(f"  {it['id']}: {len(r['groups'])} blocks, {r['sec']} s", flush=True)
        {"paddle": read_paddle, "tess": read_tess, "akhet": read_akhet}[key](todo, out, done)
    else:
        f = out / "translations" / f"{key}.json"; db = load(f, {}); reads = all_reads(out); todo = []
        for i in its:
            src = source(i, reads)
            if LANGS[i["lang"]].get(TRANSLATORS[key]["needs"]) and src and db.get(i["id"], {}).get("src") != src:
                todo.append((i, src))

        def emit(todo, tr):
            for n, (it, src) in enumerate(todo, 1):
                t = time.time(); o = [" ".join(tr(s, it).split()) for s in src]
                db[it["id"]] = dict(src=src, out=o, sec=round(time.time() - t, 2)); save(f, db)
                print(f"  {n}/{len(todo)} {it['id']}: {db[it['id']]['sec']} s", flush=True)
        if todo:
            RUN[key](key, todo, emit)


def all_reads(out):
    r = {}
    for k in READERS:
        for i, v in (load(out / "reads" / f"{k}.json", {})).items():
            r.setdefault(i, {})[k] = v
    return r


def run(out=OUT, photos=PHOTOS, phrases=True):
    OUT.mkdir(exist_ok=True); bad = []
    its = items(photos, phrases); n = sum(i["kind"] == "photo" for i in its)
    print(f"{n} photos and {len(its) - n} built-in phrases\n")
    plan = [(f"read:{k}", READERS[k]) for k in READERS if n and (k != "akhet" or (MODELS / "akhet" / "lines.onnx").exists())]
    for k, t in TRANSLATORS.items():
        if model_path(k):
            plan.append((f"translate:{k}", t["name"]))
        else:
            print(f"{t['name']}: not downloaded, skipping")
    env = dict(os.environ, HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", PYTHONUTF8="1")
    for which, name in plan:
        print(f"{'Reading' if which[0] == 'r' else 'Translating'} with {name}", flush=True)
        if subprocess.run([sys.executable, __file__, "_stage", which, str(out), str(photos), str(int(phrases))], env=env).returncode:
            bad.append(name)
    print("\nFinished." if not bad else f"\nFinished, but these had problems: {', '.join(bad)}. Their finished results are kept; run again to retry.")
    return bad


# ---------- scores ----------
def chrf(hyp, ref, n=6, beta=2):
    """Rough automatic similarity to the known translation, 0 to 100. A hint, not a verdict."""
    from collections import Counter
    h, r = (re.sub(r"\W+", "", s.lower()) for s in (hyp, ref)); f = []
    for k in range(1, n + 1):
        a, b = (Counter(s[i:i + k] for i in range(len(s) - k + 1)) for s in (h, r))
        if not a or not b:
            continue
        m = sum((a & b).values()); p, q = m / sum(a.values()), m / sum(b.values())
        f.append((1 + beta**2) * p * q / (beta**2 * p + q) if m else 0)
    return 100 * sum(f) / len(f) if f else 0


def char_accuracy(got, true):
    a, b = (re.sub(r"\s+", "", s) for s in (got, true))
    if not b:
        return None
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        prev, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (x != y))
    return max(0, 1 - row[-1] / len(b))


def numbers_kept(src, out):
    """Digits in the original that went missing. Catches changed prices and dates."""
    import unicodedata
    d = lambda s: re.findall(r"\d+", "".join(str(unicodedata.digit(c)) if c.isdigit() else c for c in s))
    o = d(" ".join(out)); return [x for x in d(" ".join(src)) if x not in o]


def cards(out=OUT, photos=PHOTOS, phrases=True):
    reads = all_reads(out); trs = {k: load(out / "translations" / f"{k}.json", {}) for k in TRANSLATORS}; res = []
    for it in items(photos, phrases):
        src = source(it, reads); opts = {}
        for k, db in trs.items():
            r = db.get(it["id"])
            if r and r["src"] == src:
                key = re.sub(r"\W+", " ", " ".join(r["out"]).lower()).strip()
                if it["lang"] == "egyptian":
                    key += k
                opts.setdefault(key, dict(out=r["out"], models=[]))["models"].append(k)
        o = list(opts.values()); o.sort(key=lambda v: hashlib.sha1((it["id"] + v["models"][0]).encode()).hexdigest())
        for v in o:
            v["missing"] = numbers_kept(src, v["out"]) if it["lang"] != "egyptian" else []
        rd = [dict(reader=k, text=v["groups"], sec=v["sec"], fp=v["fp"], acc=char_accuracy("".join(v["groups"]), it["truth"]) if it.get("truth") else None)
              for k, v in reads.get(it["id"], {}).items()]
        marked = reads.get(it["id"], {}).get("akhet", {}).get("marked")
        res.append(dict(it, src=src, options=o, reads=rd, image=(marked or jpeg(it["path"], out).name) if it.get("path") else None))
    return res


def okey(text):
    return hashlib.sha1(json.dumps(text, ensure_ascii=False).encode()).hexdigest()[:12]


def results(out=OUT, photos=PHOTOS, phrases=True):
    sc = load(out / "scores.json", {}); reads = all_reads(out); trs = {k: load(out / "translations" / f"{k}.json", {}) for k in TRANSLATORS}; table = {}
    for c in cards(out, photos, phrases):
        s = sc.get(c["id"], {}); L = table.setdefault(c["lang"], dict(tr={}, rd={}))
        for o in c["options"]:
            for m in o["models"]:
                t = L["tr"].setdefault(m, dict(n=0, pts=0, photo=0, chrf=[], sec=[], lost=0)); v = s.get("t:" + okey(o["out"]))
                t["sec"].append(trs[m][c["id"]]["sec"]); t["lost"] += bool(o["missing"])
                if c.get("ref"):
                    t["chrf"].append(chrf(re.sub(r"\s*\[.*\]$", "", " ".join(o["out"])) if c["lang"] == "egyptian" else " ".join(o["out"]), c["ref"]))
                if v is not None:
                    t["n"] += 1; t["pts"] += v; t["photo"] += c["kind"] == "photo"
        for r in c["reads"]:
            q = L["rd"].setdefault(r["reader"], dict(n=0, pts=0, sec=[])); q["sec"].append(r["sec"])
            v = r["acc"] if r["acc"] is not None else (s.get("r:" + okey([r["reader"], r["text"]])) / 2 if "r:" + okey([r["reader"], r["text"]]) in s else None)
            if v is not None:
                q["n"] += 1; q["pts"] += v
    mid = lambda a: round(sorted(a)[len(a) // 2], 1) if a else None
    final = {}
    for lang, L in table.items():
        tr = [dict(model=m, name=TRANSLATORS[m]["name"], phone=TRANSLATORS[m]["phone"], score=round(50 * t["pts"] / t["n"]) if t["n"] else None, judged=t["n"], photos=t["photo"],
                   auto=round(sum(t["chrf"]) / len(t["chrf"])) if t["chrf"] else None, sec=mid(t["sec"]), lost=t["lost"]) for m, t in L["tr"].items()]
        rd = [dict(reader=READERS[r], score=round(100 * q["pts"] / q["n"]) if q["n"] else None, judged=q["n"], sec=mid(q["sec"])) for r, q in L["rd"].items()]
        rank = lambda x: (-(x["score"] if x["score"] is not None else -1), -(x.get("auto") or 0), x["sec"] or 0)
        tr.sort(key=rank); rd.sort(key=rank)
        phone = [x for x in tr if x["phone"] and x["score"] is not None]
        final[lang] = dict(translators=tr, readers=rd, winner=phone[0]["name"] if phone else None, winner_score=phone[0]["score"] if phone else None,
                           tie=[x["name"] for x in phone[1:] if phone and phone[0]["score"] - x["score"] < 5], judged=max([x["judged"] for x in tr], default=0))
    save(out / "winners.json", final)
    return final


def report():
    R = results()
    if not R:
        return print("Nothing to report yet. Start with bash kit run")
    for lang, L in R.items():
        print(f"\n{lang.upper()}   " + (f"winner: {L['winner']} ({L['winner_score']}/100)" + (f", close: {', '.join(L['tie'])}" if L["tie"] else "") if L["winner"] else "not judged yet"))
        for x in L["readers"]:
            print(f"  reads      {x['reader']:<22} {'-' if x['score'] is None else x['score']:>4}   {x['sec']} s")
        for x in L["translators"]:
            print(f"  translates {x['name']:<22} {'-' if x['score'] is None else x['score']:>4}   {x['sec']} s   similarity {x['auto'] if x['auto'] is not None else '-'}" + (f"   dropped numbers in {x['lost']}" if x["lost"] else ""))
    print("\nFewer than 8 judged items in a language is a hint, not a result. Times are for this Mac; the iPhone will be slower.\nSaved to results/winners.json")


# ---------- judging page ----------
def judge(port=8765, out=OUT, open_browser=True):
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
    import threading, webbrowser
    lock = threading.Lock(); allowed = None

    class H(BaseHTTPRequestHandler):
        def log_message(self, *a): pass

        def send(self, body, kind="application/json", code=200):
            b = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
            self.send_response(code); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(b))); self.send_header("Cache-Control", "no-store"); self.end_headers(); self.wfile.write(b)

        def ok(self):
            return self.headers.get("Host") in allowed and self.headers.get("Origin", f"http://{self.headers.get('Host')}") == f"http://{self.headers.get('Host')}"

        def do_GET(self):
            if not self.ok():
                return self.send({}, code=403)
            if self.path == "/":
                return self.send((ROOT / "judge.html").read_bytes(), "text/html; charset=utf-8")
            if self.path == "/data":
                cs = []
                for c in cards(out):
                    if not c["src"] and not c["reads"]:
                        continue
                    cs.append(dict(id=c["id"], lang=c["lang"], kind=c["kind"], image=c["image"], src=c["src"], truth=bool(c.get("truth")), ref=c.get("ref"),
                                   options=[dict(key="t:" + okey(o["out"]), out=o["out"], missing=o["missing"]) for o in c["options"]],
                                   reads=[dict(key="r:" + okey([r["reader"], r["text"]]), text=r["text"], acc=r["acc"]) for r in c["reads"]]))
                return self.send(dict(cards=cs, scores=load(out / "scores.json", {})))
            if self.path == "/report":
                return self.send(results(out))
            m = re.fullmatch(r"/img/([0-9a-f]{16}(-signs)?\.jpg)", self.path)
            if m and (out / "images" / m[1]).exists():
                return self.send((out / "images" / m[1]).read_bytes(), "image/jpeg")
            self.send({}, code=404)

        def do_POST(self):
            if not self.ok() or self.path != "/score":
                return self.send({}, code=403)
            d = json.loads(self.rfile.read(min(int(self.headers.get("Content-Length", 0)), 10000)))
            with lock:
                s = load(out / "scores.json", {}); e = s.setdefault(str(d["id"]), {})
                if d["v"] in (0, 1, 2):
                    e[str(d["key"])] = d["v"]
                else:
                    e.pop(str(d["key"]), None)
                save(out / "scores.json", s)
            self.send({"ok": True})
    srv = ThreadingHTTPServer(("127.0.0.1", port), H); allowed = {f"127.0.0.1:{port}", f"localhost:{port}"}
    print(f"Judging page: http://127.0.0.1:{port}\nScores save as you go. Press Control-C here when you're done.")
    if open_browser:
        webbrowser.open(f"http://127.0.0.1:{port}")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print("\nSaved. See the winners with bash kit report")


# ---------- downloads and self-test ----------
def download(only):
    from huggingface_hub import snapshot_download
    unknown = set(only) - set(TRANSLATORS) - {"readers"}
    if unknown:
        sys.exit(f"Unknown: {', '.join(unknown)}. Choose from: readers, {', '.join(TRANSLATORS)}")
    want = [k for k in TRANSLATORS if not only or k in only]; need = sum(TRANSLATORS[k]["gb"] for k in want if not model_path(k)); free = shutil.disk_usage(ROOT).free / 1e9
    print(f"To download: about {need:.0f} GB. Free space: {free:.0f} GB.")
    if free < need + 5:
        sys.exit("Not enough free space. Make room, or name fewer models, such as: bash kit download hy-1.8b tgemma-4b")
    bad = []
    for k in want:
        t = TRANSLATORS[k]; print(f"\n{t['name']} from {t['repo']}", flush=True)
        try:
            snapshot_download(t["repo"], local_dir=MODELS / k, allow_patterns=[t["file"]] if t["file"].endswith(".gguf") else None)
            if not model_path(k):
                raise RuntimeError(f"{t['file']} was not in the repository")
        except Exception as e:
            bad.append(t["name"]); print(f"  Problem: {str(e).splitlines()[0][:300]}")
            if "gated" in str(e).lower() or "401" in str(e):
                print(f"  Accept the terms at https://huggingface.co/{t['repo']} then run: .venv/bin/hf auth login")
    if not only or "readers" in only:
        print("\nPaddleOCR readers", flush=True)
        os.environ.setdefault("PADDLE_PDX_DISABLE_MODEL_SOURCE_CHECK", "True")
        try:
            from paddleocr import PaddleOCR
            for c in ["ch", "la", "is", "korean", "ru", "el", "hi"]:
                PaddleOCR(lang=c, use_doc_orientation_classify=False, use_doc_unwarping=False, use_textline_orientation=False)
        except Exception as e:
            bad.append("PaddleOCR"); print(f"  Problem: {str(e).splitlines()[0][:300]}")
    print("\nAll set. Next: bash kit check" if not bad else f"\nNot finished: {', '.join(bad)}. Run the same command again; it picks up where it stopped.")


def check():
    """Draws simple signs, then runs everything on them. Shows whether the parts work, not how good they are."""
    from PIL import Image, ImageDraw, ImageFont
    d = ROOT / "check"; shutil.rmtree(d, ignore_errors=True); ph = load(ROOT / "phrases.json")
    fonts = [p for p in ["/System/Library/Fonts/Supplemental/Arial Unicode.ttf", "/Library/Fonts/Arial Unicode.ttf"] + os.environ.get("KIT_FONTS", "").split(":") if p and Path(p).exists()]
    if not fonts:
        sys.exit("Arial Unicode is missing from this Mac, so the check can't draw signs. Skip to bash kit run")
    for lang in LANGS:
        if lang == "egyptian":
            continue
        t, r = ph[lang][0]; (d / "photos" / lang).mkdir(parents=True)
        f = ImageFont.truetype(fonts[0], 72); w = int(f.getlength(t)) + 160
        im = Image.new("RGB", (w, 260), "#f6f1e6"); ImageDraw.Draw(im).text((80, 80), t, "#1b1412", f); im.save(d / "photos" / lang / "sign.png")
    run(d / "results", d / "photos", False)
    rd, trs = all_reads(d / "results"), {k: load(d / "results" / "translations" / f"{k}.json", {}) for k in TRANSLATORS}
    print("\nWhat came back for one easy sign per language:")
    for lang in LANGS:
        if lang == "egyptian":
            continue
        i = f"{lang}/sign.png"; t = ph[lang][0][0]
        acc = [f"{READERS[k]} {100 * char_accuracy(''.join(v['groups']), t):.0f}%" for k, v in rd.get(i, {}).items()]
        print(f"\n{lang}: {t}\n  read:  {', '.join(acc) or 'NOTHING'}")
        for k, db in trs.items():
            if i in db:
                print(f"  {TRANSLATORS[k]['name']:<22} {' / '.join(db[i]['out'])}")
    print("\nIf most lines look sensible, the kit works. Next: add photos, then bash kit run")


# ---------- runes ----------
RUNES = {"ᚠ": "f", "ᚢ": "u/o/y/ø/w", "ᚦ": "þ/ð", "ᚬ": "ą/o", "ᚭ": "ą/o", "ᚱ": "r", "ᚴ": "k/g", "ᚼ": "h", "ᚽ": "h", "ᚾ": "n", "ᚿ": "n", "ᛁ": "i/e/j", "ᛅ": "a/æ", "ᛆ": "a/æ",
         "ᛋ": "s", "ᛌ": "s", "ᛏ": "t/d", "ᛐ": "t/d", "ᛒ": "b/p", "ᛓ": "b/p", "ᛘ": "m", "ᛙ": "m", "ᛚ": "l", "ᛦ": "ʀ", "ᚨ": "a", "ᚲ": "k", "ᚷ": "g", "ᚹ": "w", "ᚺ": "h", "ᚻ": "h",
         "ᛃ": "j", "ᛄ": "j", "ᛇ": "ï", "ᛈ": "p", "ᛉ": "z", "ᛊ": "s", "ᛖ": "e", "ᛗ": "m", "ᛜ": "ŋ", "ᛝ": "ŋ", "ᛞ": "d", "ᛟ": "o", "᛫": " ", "᛬": " ", "᛭": " "}


def runes(text):
    print("letters:  " + "".join(RUNES.get(c, c).split("/")[0] for c in text))
    multi = {c: RUNES[c] for c in text if "/" in RUNES.get(c, "")}
    if multi:
        print("could be: " + "   ".join(f"{c} = {v.replace('/', ' or ')}" for c, v in multi.items()))


def main():
    a = sys.argv[1:] or ["help"]; c = a[0]
    if c == "_stage":
        return stage(a[1], Path(a[2]), Path(a[3]), a[4] == "1")
    if c == "folders":
        for l in LANGS:
            (PHOTOS / l).mkdir(parents=True, exist_ok=True)
        return print(f"  {len(LANGS)} folders ready in photos/")
    if c == "run":
        bad = run(); print("Next: bash kit judge"); sys.exit(bool(bad))
    if c == "runes" and len(a) > 1:
        return runes(" ".join(a[1:]))
    if c == "download":
        return download(a[1:])
    f = {"check": check, "judge": judge, "report": report}.get(c)
    f() if f else print(__doc__)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit("\nStopped. Finished results are saved.")
