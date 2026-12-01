"""Частотные характеристики варианта 044. Единицы СИ, фазовый сдвиг в градусах."""

import cmath
import json
import math
from pathlib import Path


U = 9                  # Действующее значение источника, В
L = 14.004e-3          # Гн
C = 38.49e-6           # Ф
R_COIL = 10            # Ом
R_SERIES = 30          # Ом, опыт 2.1
R_PARALLEL = 19        # Ом, опыт 2.2


def impedances(frequency):
    omega = 2 * math.pi * frequency
    return complex(R_COIL, omega * L), 1 / (1j * omega * C)


def series_point(frequency):
    coil, capacitor = impedances(frequency)
    impedance = R_SERIES + coil + capacitor
    current = U / abs(impedance)
    return dict(f=frequency, phi=math.degrees(cmath.phase(impedance)), i=current,
                ur=current * R_SERIES, uk=current * abs(coil), uc=current * abs(capacitor))


def parallel_point(frequency):
    coil, capacitor = impedances(frequency)
    i_coil = U / coil
    i_rc = U / (R_PARALLEL + capacitor)
    current = i_coil + i_rc
    return dict(f=frequency, phi=-math.degrees(cmath.phase(current)), i=abs(current),
                il=abs(i_coil), ic=abs(i_rc))


if __name__ == "__main__":
    rho_sq = L / C
    f_series = 1 / (2 * math.pi * math.sqrt(L * C))
    f_parallel = f_series * math.sqrt((rho_sq - R_COIL**2) / (rho_sq - R_PARALLEL**2))
    results = {
        "series": [series_point(k * f_series / 10) for k in range(1, 21)],
        "parallel": [parallel_point(k * f_parallel / 10) for k in range(1, 21)],
    }
    Path(__file__).with_name("calculated.json").write_text(json.dumps(results, indent=2) + "\n")
