#!/usr/bin/env python3
"""Breaks a copy of the sources one way at a time and says which tests notice.
Usage: mutate.py SCRATCH-FOLDER CHANGES.txt [WORKERS]
CHANGES.txt: blocks of four lines, separated by an empty line: name, file under Sources, old text, new text. The old text occurs once."""
import re, shutil, subprocess, sys, threading, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
scratch, workers = pathlib.Path(sys.argv[1]), int(sys.argv[3]) if len(sys.argv) > 3 else 2
changes = [b.split("\n") for b in open(sys.argv[2]).read().strip("\n").split("\n\n")]
for name, file, old, new in changes:
    count = (root / "Sources" / file).read_text().count(old)
    if count != 1: sys.exit(f"{name}: the text occurs {count} times")
lock = threading.Lock(); survived = []
def test(copy):
    out = ""
    for part in ("FanfoldKitTests", "FanfoldAppTests"):
        try: r = subprocess.run(["swift", "test", "--package-path", copy, "--filter", part], capture_output=True, text=True, timeout=240)
        except subprocess.TimeoutExpired: return "HUNG", ["(hung)"]
        out += r.stdout + r.stderr
    names = set(re.findall(r"✘ Test (\w+)\(", out)) | set(re.findall(r"-\[\w+\.\w+ (\w+)\]\" failed|error: -\[\S+ (\w+)\]", out) and
            [a or b for a, b in re.findall(r"-\[\w+\.\w+ (\w+)\]' failed|error: -\[\S+ (\w+)\]", out)])
    ran = re.search(r"Test run with [1-9]\d* tests.* (passed|failed)", out) and re.search(r"Executed [1-9]\d* tests", out)
    why = re.findall(r"CanvasTests.swift:\d+: error: .{0,160}", out)
    return out, sorted(names) + why[:2] if ran else ["(build or run failed) " + " ".join(re.findall(r"error: .{0,120}", out)[:2])]
def work(n):
    copy = scratch / f"mutant{n}"
    if copy.exists(): shutil.rmtree(copy)
    copy.mkdir(parents=True)
    for part in ("Sources", "Tests"): shutil.copytree(root / part, copy / part)
    # A change may leave something unused.
    (copy / "Package.swift").write_text((root / "Package.swift").read_text().replace(".treatAllWarnings(as: .error)", ""))
    out, failed = test(copy)
    with lock: print(f"worker {n}, unbroken:", failed or "all pass", flush=True)
    if failed: return
    for name, file, old, new in changes[n::workers]:
        path = copy / "Sources" / file; text = path.read_text()
        path.write_text(text.replace(old, new)); out, failed = test(copy); path.write_text(text)
        if not failed: survived.append(name)
        with lock: print(f"{name:22}", failed or "SURVIVED", flush=True)
    shutil.rmtree(copy)
threads = [threading.Thread(target=work, args=(n,)) for n in range(workers)]
[t.start() for t in threads]; [t.join() for t in threads]
print("survived:", survived or "none")
