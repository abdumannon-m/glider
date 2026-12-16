"""Use Glider's existing synthetic fixtures to test all rows and absent or duplicate targets.
Run with python3 check_lists.py /path/to/glider/bench /path/to/compiled-probe.
Requires Pillow like make_screens.py. Writes only results to stdout.
"""
import sys, json, csv, random, subprocess, tempfile, io
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]).resolve()))
import make_screens as fixtures

with tempfile.TemporaryDirectory() as scratch:
    folder = Path(scratch)
    tasks, labels = [], []
    def add(kind, say, target=None):
        labels.append([seed, kind, say])
        tasks.append(dict(id=len(tasks), image=filename, say=say, tool="click",
                          target=target or [-2,-2,-1,-1], also_ok=[]))
    for seed in (11,23,37,53,71):
        rng = random.Random(seed)
        for name, generate in (("files", fixtures.files), ("mail", fixtures.mail)):
            image, boxes, names = generate(rng)
            filename = f"{name}-{seed}.png"
            image.save(folder / filename)
            if name == "files":
                for fn in names:
                    add("file", "Open " + Path(fn).stem.replace("_", " ") + ".", boxes["file:" + fn])
                for missing in ("invoice 1044", "budget 2024", "report final v3", "notes new"):
                    add("absent", "Open " + missing + ".")
            else:
                for sender in names:
                    add("sender", f"Open the email from {sender}.", boxes["msg:" + sender])
                for duplicate in ("Junk","Archive"):
                    add("ambiguous", f"Click {duplicate}.")
    (folder/"tasks.json").write_text(json.dumps(tasks))
    result = subprocess.run([str(Path(sys.argv[2]).resolve()), str(folder), "1"],
                            stdout=subprocess.PIPE, text=True, check=True)
    out = csv.writer(sys.stdout)
    out.writerow(["mode","seed","case","request","result","x","y"])
    for row in csv.DictReader(io.StringIO(result.stdout)):
        if row["round"] != "1": continue
        label = labels[int(row["task"])]
        verdict = row["outcome"]
        if label[1] in ("ambiguous","absent") and verdict != "defer": verdict = "false proposal"
        out.writerow([row["mode"], *label, verdict, row["x"], row["y"]])
