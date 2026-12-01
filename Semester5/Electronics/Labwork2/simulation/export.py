"""Экспорт временных рядов и измерений из RAW шести схем LTspice."""

import argparse
import csv
import json
import math
import struct
from bisect import bisect_left
from pathlib import Path


def read_steps(path):
    """Формат вещественного RAW при numdgt=15 и plotwinsize=0."""
    raw = path.read_bytes()
    marker = "Binary:\n".encode("utf-16-le")
    head, data = raw.split(marker, 1)
    head = head.decode("utf-16-le")
    flags = next(
        line for line in head.splitlines() if line.startswith("Flags:")
    ).split()
    if not {"real", "double", "nocompression"}.issubset(flags) or "FastAccess" in flags:
        raise ValueError(f"Неподдерживаемый формат: {path}")
    names = [
        s.split()[1] for s in head.split("Variables:\n")[1].splitlines() if s.strip()
    ]
    steps = [[]]
    for row in struct.iter_unpack("<" + "d" * len(names), data):
        if steps[-1] and row[0] < steps[-1][-1][0]:
            steps.append([])
        steps[-1].append(row)
    return [dict(zip(names, zip(*rows))) for rows in steps]


def signals(name, step):
    series_current = step["I(R1)"]
    sig = {"t_s": step["time"], "u_in_V": step["V(in)"], "i_A": series_current}
    if name == "parallel":
        sig.update(
            i_A=[-x for x in step["I(V1)"]], i_1_A=step["I(L1)"], i_2_A=series_current
        )
        return sig
    if "V(cap)" in step:
        sig["u_C_V"] = step["V(cap)"]
    if "V(coil)" in step:
        cap = step.get("V(cap)", [0.0] * len(series_current))
        coil = [a - b for a, b in zip(step["V(coil)"], cap)]
        sig["u_k_V" if name == "series" else "u_L_V"] = coil
    if name == "series":
        sig["u_R_V"] = [a - b for a, b in zip(step["V(in)"], step["V(coil)"])]
    return sig


def write_csv(path, columns, rows):
    with path.open("w", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(columns)
        writer.writerows([f"{v:.12g}" for v in row] for row in rows)


def at(times, values, t):
    j = bisect_left(times, t)
    if j == 0 or t == times[j]:
        return values[j]
    fraction = (t - times[j - 1]) / (times[j] - times[j - 1])
    return values[j - 1] + fraction * (values[j] - values[j - 1])


def crossing(t, y, level, since=0.0):
    for j in range(max(1, bisect_left(t, since)), len(t)):
        if y[j - 1] < level <= y[j]:
            return t[j - 1] + (t[j] - t[j - 1]) * (level - y[j - 1]) / (y[j] - y[j - 1])
    raise ValueError("Пересечение уровня не найдено")


def transition_measures(name, sig):
    t, current = sig["t_s"], sig["i_A"]
    start = 1e-9
    # Время моделирования равно 10τ. Конец полки перед спадом — 5τ + Tфр.
    end = t[-1] / 2 + start
    if name in ("rc", "rl"):
        voltage = sig["u_C_V" if name == "rc" else "u_L_V"]
        # У RC половину изменения достигает Uc=0, у RL — I=0.
        half = crossing(t, voltage if name == "rc" else current, 0)
        return {
            "t_start_s": start,
            "t_half_s": half,
            "t_end_s": end,
            "i_start_A": at(t, current, start),
            "i_end_A": at(t, current, end),
            "u_start_V": at(t, voltage, start),
            "u_end_V": at(t, voltage, end),
            "tau_s": half / math.log(2),
        }
    if name == "aperiodic":
        t1, t2 = 0.04, 0.08
        u1, u2 = (at(t, sig["u_C_V"], s) for s in (t1, t2))
        u = at(t, sig["u_in_V"], t1)
        tau = (t2 - t1) / math.log((u - u1) / (u - u2))
        return {
            "t_start_s": start,
            "i_start_A": at(t, current, start),
            "u_C_start_V": at(t, sig["u_C_V"], start),
            "u_L_start_V": at(t, sig["u_L_V"], start),
            "t1_s": t1,
            "t2_s": t2,
            "u_C_1_V": u1,
            "u_C_2_V": u2,
            "three_tau_s": 3 * tau,
        }
    # Парабола через три отсчёта уточняет вершину на адаптивной сетке.
    peaks = []
    for j in range(1, len(t) - 1):
        if t[j] <= start or current[j] <= 0:
            continue
        if current[j - 1] < current[j] >= current[j + 1]:
            x0, x2 = t[j - 1] - t[j], t[j + 1] - t[j]
            s0 = (current[j - 1] - current[j]) / x0
            s2 = (current[j + 1] - current[j]) / x2
            a = (s2 - s0) / (x2 - x0)
            b = s0 - a * x0
            offset = -b / (2 * a)
            peaks.append((t[j] + offset, current[j] + offset * (b + a * offset)))
            if len(peaks) == 2:
                break
    (t1, i1), (t2, i2) = peaks
    period = t2 - t1
    return {
        "t1_s": t1,
        "t2_s": t2,
        "i1_A": i1,
        "i2_A": i2,
        "delta_per_s": math.log(i1 / i2) / period,
        "omega_rad_s": 2 * math.pi / period,
    }


def resonance_measures(sig):
    t = sig["t_s"]
    # В RAW при .tran ... {120*T} ... время отсчитано от начала записи.
    duration = t[-1] - t[0]
    freq = 2 / duration
    result = {
        "f_Hz": freq,
        "phi_deg": 360
        * freq
        * (crossing(t, sig["i_A"], 0) - crossing(t, sig["u_in_V"], 0)),
    }
    # Разность фаз приводится к главному значению.
    result["phi_deg"] = (result["phi_deg"] + 180) % 360 - 180
    for key in ("i_A", "u_R_V", "u_k_V", "u_C_V", "i_1_A", "i_2_A"):
        if key in sig:
            y = sig[key]
            area = sum(
                (b - a) * (p * p + q * q) / 2 for a, b, p, q in zip(t, t[1:], y, y[1:])
            )
            result[key] = math.sqrt(area / duration)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "raw_dir", type=Path, help="каталог RAW переходных процессов и рабочей точки"
    )
    parser.add_argument("--out", type=Path, default=Path(__file__).parent / "data")
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    measures = {}
    for name in ("rc", "rl", "aperiodic", "oscillatory", "series", "parallel"):
        steps = read_steps(args.raw_dir / (name + ".raw"))
        if name in ("series", "parallel"):
            if len(steps) != 20:
                raise ValueError(f"{name}: ожидалось 20 шагов")
            sweep = [resonance_measures(signals(name, s)) for s in steps]
            write_csv(
                args.out / (name + "_sweep.csv"), sweep[0], (s.values() for s in sweep)
            )
            sig = signals(name, steps[9])
        else:
            sig = signals(name, steps[0])
            measures[name] = transition_measures(name, sig)
        write_csv(args.out / (name + ".csv"), sig, zip(*sig.values()))
    (dc,) = read_steps(args.raw_dir / "equilibrium.raw")
    for name, branch, node in [("rc", "R_RC", "cap"), ("rl", "R_RL", "coil")]:
        measures[name]["i_dc_A"] = dc[f"I({branch})"][0]
        measures[name]["u_dc_V"] = dc[f"V({node})"][0]
    (args.out / "measures.json").write_text(json.dumps(measures, indent=2) + "\n")


if __name__ == "__main__":
    main()
