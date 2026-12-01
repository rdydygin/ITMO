"""Экспорт напряжений узлов и тока стока из DC-развёртки LTspice 26."""

import argparse
import csv
import struct
from pathlib import Path


def export(raw_path, csv_path):
    header, data = raw_path.read_bytes().split("Binary:\n".encode("utf-16-le"), 1)
    header = header.decode("utf-16-le")
    fields, variables = header.split("Variables:\n")
    fields = dict(line.split(":", 1) for line in fields.splitlines() if ":" in line)
    flags = fields["Flags"].lower().split()
    if not {"real", "double", "nocompression"}.issubset(flags) or "fastaccess" in flags:
        raise ValueError(f"{raw_path}: требуется вещественный несжатый RAW (numdgt=15)")
    names = [line.split()[1].lower() for line in variables.splitlines()]
    columns = [names.index(name) for name in ("v(g)", "v(d)", "id(m1)")]
    row_format = "<" + "d" * len(names)
    if len(data) != int(fields["No. Points"]) * struct.calcsize(row_format):
        raise ValueError(f"{raw_path}: размер RAW не соответствует заголовку")

    csv_path.parent.mkdir(parents=True, exist_ok=True)
    with csv_path.open("w", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(["vgs_v", "vds_v", "id_a"])
        for row in struct.iter_unpack(row_format, data):
            writer.writerow(f"{row[col]:.12g}" for col in columns)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path)
    parser.add_argument("csv", type=Path)
    args = parser.parse_args()
    export(args.raw, args.csv)
