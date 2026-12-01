"""Графики и результаты для отчёта из двух файлов DC sweep LTspice."""

import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from matplotlib.ticker import FuncFormatter

HERE = Path(__file__).resolve().parent
DATA = HERE.parent / "simulation" / "data"
FIGURES = HERE / "figures"
BLUE = "#15537a"
RED = "#923e22"
UG = r"$U_{\mathrm{ЗИ}}$, В"
UD = r"$U_{\mathrm{СИ}}$, В"
ID = r"$I_{\mathrm{С}}$, А"
ID_MA = r"$I_{\mathrm{С}}$, мА"


def decimal(value, digits=3):
    return f"{value:.{digits}f}".replace(".", ",")


def axes_labels(ax, x_label, y_label):
    ax.set(xlabel=x_label, ylabel=y_label)
    for axis in (ax.xaxis, ax.yaxis):
        axis.set_major_formatter(FuncFormatter(lambda x, _: f"{x:g}".replace(".", ",")))
    ax.set_axisbelow(True)
    ax.grid(color="#dce2e5", linewidth=0.65)


def save(fig, name):
    fig.savefig(FIGURES / f"{name}.svg", metadata={"Date": None})
    plt.close(fig)


def transfer(data):
    x, y = data["vgs_v"], data["id_a"]
    criterion = 0.001  # A, при Uси = 10 В, Ta = 25 °С (Renesas, стр. 2).
    index = np.flatnonzero(y >= criterion)[0]
    segment = slice(index - 1, index + 1)
    threshold = np.interp(criterion, y[segment], x[segment])

    fig, (full, zoom) = plt.subplots(1, 2, figsize=(7.1, 3.05),
                                    width_ratios=(1.35, 1), layout="constrained")
    for ax in (full, zoom):
        ax.axvspan(0, threshold, color="#eaecee")
    full.plot(x, y, color=BLUE)
    full.set(xlim=(0, 20), ylim=(0, 2050), title="Полная характеристика")
    full.set_xticks([0, 5, 10, 15, 20])
    full.annotate("Отсечка", (0.7, 0), xytext=(0.8, 320), color="#363f44",
                  arrowprops={"arrowstyle": "->", "color": "#566269"})
    full.annotate("Насыщение", (5, np.interp(5, x, y)), xytext=(2.0, 755),
                  color=BLUE, arrowprops={"arrowstyle": "->", "color": BLUE})
    full.annotate("Линейный\nрежим", (16, np.interp(16, x, y)), xytext=(13, 1180),
                  color=BLUE, arrowprops={"arrowstyle": "->", "color": BLUE})
    axes_labels(full, UG, ID)

    zoom.set(title="Вблизи порога", xlim=(1.63, 1.74), ylim=(0, 2.45))
    zoom.plot(x, y * 1000, color=BLUE)
    zoom.axhline(1, color=RED, linestyle="--", linewidth=1)
    zoom.vlines(threshold, 0, 1, color=RED, linestyle=":", linewidth=1.2)
    zoom.plot(threshold, 1, "o", ms=5, color=RED)
    zoom.annotate(f"{decimal(threshold)} В", (threshold, 1), (1.634, 1.65),
                  color=RED, arrowprops={"arrowstyle": "->", "color": RED})
    zoom.set_xticks([1.64, 1.67, 1.70, 1.73])
    axes_labels(zoom, UG, ID_MA)
    save(fig, "transfer")

    return {
        "threshold": decimal(threshold),
        "gate_lo": decimal(x[index - 1]), "gate_hi": decimal(x[index]),
        "current_lo_ma": decimal(1000 * y[index - 1]), "current_hi_ma": decimal(1000 * y[index]),
        "off_pa": decimal(y[0] * 1e12), "current_20": decimal(y[-1]),
    }


def output_family(data):
    gates = np.unique(data["vgs_v"])
    fig, (full, zoom) = plt.subplots(1, 2, figsize=(7.1, 3.85),
                                    width_ratios=(1.4, 1), layout="constrained")
    colors = ("#363f44", "#94552c", "#147964", "#4759a4", "#97405c", "#337a9a", "#654278")
    for gate, color in zip(gates, colors, strict=True):
        curve = data[data["vgs_v"] == gate]
        label = f"{gate:g}".replace(".", ",") + " В"
        style = "--" if gate == 0 else "-"
        full.plot(curve["vds_v"], curve["id_a"], label=label, color=color, linestyle=style)
        if gate <= gates[1]:
            zoom.plot(curve["vds_v"], curve["id_a"] * 1000, color=color, linestyle=style)
    full.set(xlim=(0, 30), ylim=(-80, 4800), title="Семейство характеристик")
    full.legend(frameon=False, loc="upper left", handlelength=1.4, ncol=2,
                fontsize=8.5, columnspacing=.7, borderpad=.15)
    selected = data[data["vgs_v"] == 10]
    for label, x, text_at in (("Линейная", 4.0, (0.8, 1510)),
                              ("Насыщение", 21.0, (17.5, 2190))):
        y = np.interp(x, selected["vds_v"], selected["id_a"])
        full.annotate(label, (x, y), xytext=text_at, fontsize=8.5, color=colors[-2],
                      arrowprops={"arrowstyle": "->", "color": colors[-2]})
    axes_labels(full, UD, ID)
    zoom.set(xlim=(0, 30), ylim=(-.12, 1.85), title="Две нижние ветви")
    zoom.annotate(f"{gates[1]:g} В".replace(".", ","), (19, 1.29), (14, 1.64),
                  color=colors[1], arrowprops={"arrowstyle": "->", "color": colors[1]})
    zoom.annotate("Отсечка, 0 В", (19, 0), (6.2, .30),
                  arrowprops={"arrowstyle": "->", "color": colors[0]})
    axes_labels(zoom, UD, ID_MA)
    save(fig, "output")


def resistance(curve):
    u, i = curve["vds_v"], curve["id_a"]
    fig, ax = plt.subplots(figsize=(6.9, 2.8), layout="constrained")
    ax.plot(u, i, color=BLUE)
    intervals = ((0.04, 0.06, "A", "B"), (0.9, 1.1, "C", "D"))
    results = []
    for left, right, name1, name2 in intervals:
        # Используем именно строки DC-развёртки для заданных напряжений.
        i1, i2 = [i[np.isclose(u, v, rtol=0, atol=1e-8)].item() for v in (left, right)]
        ax.plot((left, right), (i1, i2), "o", color=RED, markersize=4.5)
        for v, current, name, offset in ((left, i1, name1, (-10, 6)),
                                         (right, i2, name2, (6, -11))):
            ax.annotate(name, (v, current), xytext=offset, textcoords="offset points", color=RED)
        r = (right - left) / (i2 - i1)
        results.append({
            "v1": decimal(left), "v2": decimal(right), "i1": decimal(i1), "i2": decimal(i2),
            "delta_i_ma": decimal(1000 * (i2 - i1)),
            "r_ohm": decimal(r), "r_mohm": decimal(1000 * r),
        })
    ax.annotate("Линейная область", (.13, np.interp(.13, u, i)), (.24, 2.3),
                arrowprops={"arrowstyle": "->", "color": BLUE}, color=BLUE)
    ax.annotate("Насыщение", (.73, np.interp(.73, u, i)), (.61, 5.2),
                arrowprops={"arrowstyle": "->", "color": BLUE}, color=BLUE)
    ax.set(xlim=(0, 1.3), ylim=(0, 8.6), yticks=[0, 2, 4, 6, 8])
    axes_labels(ax, UD, ID)
    save(fig, "resistance")
    return results


def application_examples(transfer_data, output_data):
    examples = {}
    for gate, name in ((4.5, "drive_4v5"), (10.0, "drive_10v")):
        curve = output_data[output_data["vgs_v"] == gate]
        # Находим падение напряжения для паспортного тока измерения Rds(on).
        vds = np.interp(15.0, curve["id_a"], curve["vds_v"])
        examples[name] = {"vds": decimal(vds), "r_mohm": decimal(1000 * vds / 15.0)}

    gates, currents = transfer_data["vgs_v"], transfer_data["id_a"]
    before, bias, after = np.interp([1.908, 1.909, 1.910], gates, currents)
    examples["amplifier"] = {
        "id_ma": decimal(1000 * bias),
        "power_w": decimal(10 * bias),
        "gm_s": decimal((after - before) / 0.002),
    }
    return examples


def main():
    plt.rcParams.update({
        "font.size": 10, "font.family": "DejaVu Sans", "axes.titlesize": 10,
        "axes.spines.right": False, "axes.spines.top": False, "axes.edgecolor": "#67737a",
        "svg.hashsalt": "HAT2168H", "lines.linewidth": 1.55,
    })
    FIGURES.mkdir(exist_ok=True)
    t = np.genfromtxt(DATA / "transfer.csv", delimiter=",", names=True)
    d = np.genfromtxt(DATA / "output.csv", delimiter=",", names=True)
    results = transfer(t)
    output_family(d)
    results["resistance"] = resistance(d[d["vgs_v"] == 2.5])
    results["imax"] = decimal(d["id_a"].max())
    results["examples"] = application_examples(t, d)
    (HERE / "results.json").write_text(json.dumps(results, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
