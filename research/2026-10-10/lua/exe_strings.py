"""Extract printable ASCII runs (len>=2) from an executable (read-only) as a set.
Also returns the raw bytes for substring checks.
usage (as script): python3 -I exe_strings.py <exe> <out.txt>"""
import re, sys

RUN = re.compile(rb"[\x20-\x7e]{2,}")


def load(path):
    data = open(path, "rb").read()
    runs = set(m.group(0).decode("ascii") for m in RUN.finditer(data))
    return data, runs


def classify(name, data, runs):
    """'exact' if a whole printable run equals name; 'nulbounded' if found as
    \0name\0; 'substring' if only inside a longer run; else None."""
    if name in runs:
        return "exact"
    b = name.encode("latin-1")
    if b"\x00" + b + b"\x00" in data:
        return "nulbounded"
    if b in data:
        return "substring"
    return None


if __name__ == "__main__":
    data, runs = load(sys.argv[1])
    with open(sys.argv[2], "w") as fh:
        for r in sorted(runs):
            fh.write(r + "\n")
    print(len(runs), "runs")
