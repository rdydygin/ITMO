"""Графики варианта 044 по осциллограммам и измерениям из LTspice."""

import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from matplotlib.ticker import MaxNLocator

REPORT = Path(__file__).resolve().parent
DATA = REPORT.parent / "simulation" / "data"
FIGURES = REPORT / "figures"

# Синяя и оранжевая кривые относятся к одним и тем же элементам на всех рисунках.
TRACES = {
    "u_in_V": (r"$u_{\mathrm{вх}}$", "#404850", "--"),
    "u_C_V": (r"$u_C$", "#096da6", "-"),
    "u_L_V": (r"$u_L$", "#bd5128", "-"),
    "u_k_V": (r"$u_k$", "#bd5128", "-"),
    "u_R_V": (r"$u_{R1}$", "#00846d", "-."),
    "i_A": (r"$i$", "#673d8f", "-"),
    "i_1_A": (r"$i_1$", "#bd5128", "--"),
    "i_2_A": (r"$i_2$", "#096da6", "-."),
    "phi_deg": (r"$\varphi$", "#404850", "-"),
}

matplotlib.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 10,
    "mathtext.fontset": "dejavusans",
    "axes.spines.top": False,
    "axes.spines.right": False,
    "axes.edgecolor": "#64686b",
    "axes.linewidth": 0.7,
    "svg.hashsalt": "ITMO-Electronics-044",
    "axes.unicode_minus": True,
})


def read_data(name):
    return np.genfromtxt(DATA / f"{name}.csv", delimiter=",", names=True)


def panels(labels, height):
    fig, axes = plt.subplots(len(labels), 1, sharex=True, squeeze=False,
                             figsize=(7.1, height))
    axes = list(axes[:, 0])
    fig.subplots_adjust(left=0.11, right=0.98, bottom=0.49 / height,
                        top=1 - 0.52 / height, hspace=0.22)
    for ax, label in zip(axes, labels):
        ax.set_ylabel(label)
        ax.tick_params(length=3, width=0.6)
        ax.grid(axis="both", color="#dbe0e3", linewidth=0.55)
        ax.set_axisbelow(True)
        ax.yaxis.set_major_locator(MaxNLocator(nbins=4, min_n_ticks=3))
        ax.margins(x=0.012, y=0.18)
    return fig, axes


def draw(ax, x, y, field):
    label, color, linestyle = TRACES[field]
    return ax.plot(x, y, label=label, linewidth=1.6, linestyle=linestyle,
                   color=color)[0]


def save(fig, lines, name):
    fig.legend(handles=lines, loc="upper center", bbox_to_anchor=(0.54, 1),
               ncol=len(lines), frameon=False, handlelength=2.4, columnspacing=1.65)
    FIGURES.mkdir(exist_ok=True)
    fig.savefig(FIGURES / f"{name}.svg", metadata={"Date": None})
    plt.close(fig)


def cursor(axes, x, label, align="center"):
    for ax in axes:
        ax.axvline(x, color="#727980", linestyle=(0, (2.5, 2.5)), linewidth=0.8)
    axes[0].annotate(label, (x, 1), xycoords=("data", "axes fraction"),
                     xytext=(0, 0), textcoords="offset points",
                     ha=align, va="bottom", fontsize=9)


def point(ax, x, y, field):
    ax.plot(x, y, "o", ms=5, mfc="white", mec=TRACES[field][1], mew=1.25,
            zorder=5)


def transient(name, output, measures):
    d = read_data(name)
    m = measures[name]
    t = d["t_s"] * 1000
    is_first_order = name in ("rc", "rl")
    # Первый положительный импульс целиком, с исходным состоянием слева.
    if is_first_order:
        use = t <= 1000 * m["t_end_s"] + 1e-10
    else:
        falling = np.where((d["u_in_V"][:-1] > 0) & (d["u_in_V"][1:] <= 0))[0]
        use = np.arange(len(t)) <= (falling[0] if len(falling) else len(t) - 1)
    t = t[use]
    fig, (voltage, current) = panels(["$u$, В", "$i$, мА"], 3.15)
    axes = [voltage, current]
    lines = []
    for field in ("u_in_V", "u_C_V", "u_L_V"):
        if field in d.dtype.names:
            lines.append(draw(voltage, t, d[field][use], field))
    lines.append(draw(current, t, 1000 * d["i_A"][use], "i_A"))
    current.set_xlabel("$t$, мс")

    if is_first_order:
        field = "u_C_V" if name == "rc" else "u_L_V"
        for when, label, align in (("start", "$0^+$", "left"),
                                   ("half", "$t_{0,5}$", "center"),
                                   ("end", "$5\\tau$", "right")):
            x = m[f"t_{when}_s"] * 1000
            cursor(axes, x, label, align)
            if when == "half":
                # Отметки на обеих зависимостях при прохождении середины перепада.
                point(voltage, x, np.interp(x, t, d[field][use]), field)
                point(current, x, 1000 * np.interp(x, t, d["i_A"][use]), "i_A")
            else:
                point(voltage, x, m[f"u_{when}_V"], field)
                point(current, x, 1000 * m[f"i_{when}_A"], "i_A")
    elif name == "aperiodic":
        x = m["t_start_s"] * 1000
        cursor(axes, x, "$0^+$", "left")
        point(voltage, x, m["u_C_start_V"], "u_C_V")
        point(voltage, x, m["u_L_start_V"], "u_L_V")
        point(current, x, 1000 * m["i_start_A"], "i_A")
        for idx in (1, 2):
            x = m[f"t{idx}_s"] * 1000
            cursor(axes, x, f"$t_{idx}$")
            point(voltage, x, np.interp(x, t, d["u_C_V"][use]), "u_C_V")
    else:
        for idx in (1, 2):
            x = m[f"t{idx}_s"] * 1000
            cursor(axes, x, f"$t_{idx}$")
            point(current, x, m[f"i{idx}_A"] * 1000, "i_A")
    save(fig, lines, output)


def resonant_wave(name):
    d = read_data(name)
    t = d["t_s"] * 1000
    if name == "series":
        fig, (voltage, ax) = panels(["$u$, В", "$i$, А"], 3.05)
        lines = [draw(voltage, t, d[k], k) for k in ("u_in_V", "u_R_V", "u_k_V", "u_C_V")]
        lines.append(draw(ax, t, d["i_A"], "i_A"))
    else:
        fig, (voltage, ax) = panels(["$u$, В", "$i$, А"], 3.05)
        lines = [draw(voltage, t, d["u_in_V"], "u_in_V")]
        lines.extend(draw(ax, t, d[k], k) for k in ("i_A", "i_1_A", "i_2_A"))
    ax.set_xlabel("$t$, мс")
    save(fig, lines, f"{name}_wave")


def response(name):
    d = read_data(f"{name}_sweep")
    f = d["f_Hz"]
    calc = json.loads((REPORT / "calculated.json").read_text())[name]
    f_calc = [row["f"] for row in calc]

    def compare(ax, field, key):
        line = draw(ax, f_calc, [row[key] for row in calc], field)
        ax.plot(f, d[field], linestyle="none", marker="o", markersize=3.5,
                color=line.get_color(), markeredgewidth=0)
        return line

    if name == "series":
        fig, (voltage, current, phase) = panels(["$U$, В", "$I$, А", r"$\varphi$, °"], 3.9)
        lines = [compare(voltage, k, v) for k, v in
                 (("u_R_V", "ur"), ("u_k_V", "uk"), ("u_C_V", "uc"))]
        lines.append(compare(current, "i_A", "i"))
    else:
        fig, (current, phase) = panels(["$I$, А", r"$\varphi$, °"], 3.55)
        lines = [compare(current, k, v) for k, v in
                 (("i_A", "i"), ("i_1_A", "il"), ("i_2_A", "ic"))]
        zoom = phase.inset_axes([0.60, 0.53, 0.38, 0.44])
        zoom.plot(f_calc[9:], [row["phi"] for row in calc[9:]], color=TRACES["phi_deg"][1])
        zoom.plot(f[9:], d["phi_deg"][9:], "o", ms=3, color=TRACES["phi_deg"][1])
        zoom.set_xlim(f[9] * 0.99, f[-1] * 1.01)
        zoom.set_ylim(-0.020, 0.003)
        zoom.set_yticks([-0.02, 0])
        zoom.set_xticks([2500, 4000])
        zoom.tick_params(labelsize=8, length=2, pad=1)
        zoom.grid(color="#dbe0e3", linewidth=0.55)
    lines.append(compare(phase, "phi_deg", "phi"))
    for line in lines:  # Прописные буквы для действующих значений.
        line.set_label(line.get_label().replace("u_", "U_").replace("$i", "$I"))
    cursor(fig.axes, f[9], "$f_0$" if name == "series" else "$f_0''$")
    phase.set_xlabel("$f$, Гц")
    save(fig, lines, f"{name}_sweep")


if __name__ == "__main__":
    measures = json.loads((DATA / "measures.json").read_text())
    for name, output in (("rc", "rc"), ("rl", "rl"), ("aperiodic", "rlc_aperiodic"),
                         ("oscillatory", "rlc_oscillatory")):
        transient(name, output, measures)
    for name in ("series", "parallel"):
        resonant_wave(name)
        response(name)
