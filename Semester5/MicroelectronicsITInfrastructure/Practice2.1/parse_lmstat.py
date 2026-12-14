#!/usr/bin/env python3
"""Парсер лога FlexNet lmstat для анализа использования EDA-лицензий.

Выполняет задачи Практики 2.1:
- парсинг файла lmstat_output.txt;
- извлечение статистики по каждому feature (total, in_use, available, utilization_pct);
- извлечение всех пользовательских сессий с временем старта и расчётом длительности;
- выявление «мёртвых» сессий (>24 ч относительно времени снимка) и сессий,
  начавшихся до понедельника (выходные дни);
- сохранение таблиц в CSV, сводки в JSON и диаграммы загрузки в SVG.
"""

from __future__ import annotations

import argparse
import csv
import html
import json
import re
from dataclasses import asdict, dataclass
from datetime import datetime
from pathlib import Path
from typing import Iterable

SNAPSHOT_RE = re.compile(
    r"Flexible License Manager status on\s+"
    r"(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)\s+"
    r"(?P<month>\d{1,2})/(?P<day>\d{1,2})/(?P<year>\d{4})\s+"
    r"(?P<hour>\d{2}):(?P<minute>\d{2})"
)
SERVER_STATUS_RE = re.compile(r"^License server status:\s*(?P<addr>\S+)")
SERVER_UP_RE = re.compile(
    r"^(?P<host>\S+):\s+license server\s+(?P<state>.+)$"
)
LICENSE_FILE_RE = re.compile(
    r"License file\(s\) on [^:]+:\s*(?P<path>[^:\s]+)"
)
VENDOR_DAEMON_RE = re.compile(
    r"^\s+(?P<name>[A-Za-z0-9_]+):\s+(?P<state>UP|DOWN)\s+(?P<version>\S+)"
)
FEATURE_HEADER_RE = re.compile(
    r"^Users of (?P<feature>[^:]+):\s+"
    r"\(Total of (?P<total>\d+) licenses? issued;\s+"
    r"Total of (?P<in_use>\d+) licenses? in use\)"
)
FEATURE_META_RE = re.compile(
    r'^\s+"(?P<feature>[^"]+)"\s+(?P<version>v\S+),\s+vendor:\s+(?P<vendor>\S+)'
)
SESSION_RE = re.compile(
    r"^\s+(?P<user>\S+)\s+(?P<host>\S+)\s+(?P<display>\S+)\s+"
    r"\((?P<version>[^)]+)\)\s+"
    r"\((?P<server>[^/\s]+)/(?P<port>\d+)\s+(?P<handle>\d+)\),\s+"
    r"start\s+(?P<dow>Mon|Tue|Wed|Thu|Fri|Sat|Sun)\s+"
    r"(?P<month>\d{1,2})/(?P<day>\d{1,2})\s+"
    r"(?P<hour>\d{2}):(?P<minute>\d{2})"
    r"(?P<extra>.*)$"
)


@dataclass
class SessionRecord:
    feature: str
    vendor: str
    user: str
    host: str
    display: str
    version: str
    server: str
    port: int
    handle: int
    start_raw: str
    start_iso: str
    duration_hours: float
    duration_minutes: int
    duration_hm: str
    started_before_monday: bool
    is_dead: bool
    session_status: str
    queued: bool = False


@dataclass
class FeatureRecord:
    feature: str
    vendor: str
    version: str
    total: int
    in_use: int
    available: int
    utilization_pct: float
    active_sessions: int
    dead_sessions: int
    borderline_weekend_sessions: int
    weekend_sessions: int
    queued: int
    status: str


@dataclass
class LmstatReport:
    snapshot_iso: str
    snapshot_display: str
    server_address: str
    server_state: str
    license_files: list[str]
    vendor_daemons: dict[str, dict[str, str]]
    dead_threshold_hours: float
    features: list[FeatureRecord]
    sessions: list[SessionRecord]


def format_duration_hm(total_minutes: int) -> str:
    hours, minutes = divmod(total_minutes, 60)
    return f"{hours}ч {minutes:02d}м"


def resolve_session_datetime(
    snapshot: datetime, month: int, day: int, hour: int, minute: int
) -> datetime:
    """Восстанавливает дату начала сессии (с учётом возможного перехода через год)."""
    year = snapshot.year
    candidate = datetime(year, month, day, hour, minute)
    if candidate > snapshot:
        candidate = datetime(year - 1, month, day, hour, minute)
    return candidate


def parse_lmstat(
    text: str,
    now_override: datetime | None = None,
    dead_threshold_hours: float = 24.0,
) -> LmstatReport:
    """Парсит текстовый вывод FlexNet lmstat -a."""
    snapshot_dt = now_override
    server_address = ""
    server_state = ""
    license_files: list[str] = []
    vendor_daemons: dict[str, dict[str, str]] = {}

    if snapshot_dt is None:
        m_snap = SNAPSHOT_RE.search(text)
        if not m_snap:
            raise ValueError("Не удалось определить дату/время снимка в заголовке lmstat.")
        snapshot_dt = datetime(
            int(m_snap.group("year")),
            int(m_snap.group("month")),
            int(m_snap.group("day")),
            int(m_snap.group("hour")),
            int(m_snap.group("minute")),
        )

    monday_start = datetime(snapshot_dt.year, snapshot_dt.month, snapshot_dt.day, 0, 0)

    raw_features: list[dict[str, object]] = []
    sessions: list[SessionRecord] = []
    current_feature: dict[str, object] | None = None
    in_vendor_section = False

    for line in text.splitlines():
        if m := SERVER_STATUS_RE.match(line):
            server_address = m.group("addr")
            continue
        if m := LICENSE_FILE_RE.search(line):
            license_files.append(m.group("path"))
            continue
        if m := SERVER_UP_RE.match(line):
            server_state = f"{m.group('host')}: {m.group('state').strip()}"
            continue
        if line.startswith("Vendor daemon status"):
            in_vendor_section = True
            continue
        if in_vendor_section:
            if m := VENDOR_DAEMON_RE.match(line):
                vendor_daemons[m.group("name")] = {
                    "state": m.group("state"),
                    "version": m.group("version"),
                }
                continue
            if line.strip() == "":
                in_vendor_section = False
                continue

        if m := FEATURE_HEADER_RE.match(line):
            total = int(m.group("total"))
            in_use = int(m.group("in_use"))
            current_feature = {
                "feature": m.group("feature").strip(),
                "vendor": "",
                "version": "",
                "total": total,
                "in_use": in_use,
                "available": total - in_use,
                "queued": 0,
            }
            raw_features.append(current_feature)
            continue

        if current_feature is None:
            continue

        if m := FEATURE_META_RE.match(line):
            current_feature["version"] = m.group("version")
            current_feature["vendor"] = m.group("vendor")
            continue

        if m := SESSION_RE.match(line):
            start_dt = resolve_session_datetime(
                snapshot_dt,
                int(m.group("month")),
                int(m.group("day")),
                int(m.group("hour")),
                int(m.group("minute")),
            )
            delta = snapshot_dt - start_dt
            duration_minutes = int(round(delta.total_seconds() / 60))
            duration_hours = round(delta.total_seconds() / 3600, 2)
            is_dead = duration_hours > dead_threshold_hours
            started_before_monday = start_dt < monday_start
            extra = m.group("extra") or ""
            is_queued = "QUEUED" in extra.upper()
            if is_queued:
                current_feature["queued"] = int(current_feature["queued"]) + 1

            if is_dead:
                session_status = "dead"
            elif started_before_monday:
                session_status = "borderline_weekend"
            else:
                session_status = "active"

            start_raw = (
                f"{m.group('dow')} {m.group('month')}/{m.group('day')} "
                f"{m.group('hour')}:{m.group('minute')}"
            )
            sessions.append(
                SessionRecord(
                    feature=str(current_feature["feature"]),
                    vendor=str(current_feature["vendor"]),
                    user=m.group("user"),
                    host=m.group("host"),
                    display=m.group("display"),
                    version=m.group("version"),
                    server=m.group("server"),
                    port=int(m.group("port")),
                    handle=int(m.group("handle")),
                    start_raw=start_raw,
                    start_iso=start_dt.strftime("%Y-%m-%d %H:%M"),
                    duration_hours=duration_hours,
                    duration_minutes=duration_minutes,
                    duration_hm=format_duration_hm(duration_minutes),
                    started_before_monday=started_before_monday,
                    is_dead=is_dead,
                    session_status=session_status,
                    queued=is_queued,
                )
            )

    features: list[FeatureRecord] = []
    for item in raw_features:
        fname = str(item["feature"])
        feat_sessions = [s for s in sessions if s.feature == fname]
        dead_cnt = sum(1 for s in feat_sessions if s.is_dead)
        borderline_cnt = sum(
            1 for s in feat_sessions if s.session_status == "borderline_weekend"
        )
        weekend_cnt = sum(1 for s in feat_sessions if s.started_before_monday)
        active_cnt = len(feat_sessions) - dead_cnt - borderline_cnt

        total = int(item["total"])
        in_use = int(item["in_use"])
        available = int(item["available"])
        util_pct = round((in_use / total) * 100, 2) if total > 0 else 0.0

        if available == 0:
            status = "exhausted"
        elif util_pct >= 80.0:
            status = "high"
        elif util_pct >= 50.0:
            status = "moderate"
        else:
            status = "underutilized"

        features.append(
            FeatureRecord(
                feature=fname,
                vendor=str(item["vendor"]),
                version=str(item["version"]),
                total=total,
                in_use=in_use,
                available=available,
                utilization_pct=util_pct,
                active_sessions=active_cnt,
                dead_sessions=dead_cnt,
                borderline_weekend_sessions=borderline_cnt,
                weekend_sessions=weekend_cnt,
                queued=int(item["queued"]),
                status=status,
            )
        )

    return LmstatReport(
        snapshot_iso=snapshot_dt.strftime("%Y-%m-%d %H:%M"),
        snapshot_display=snapshot_dt.strftime("%d.%m.%Y %H:%M"),
        server_address=server_address,
        server_state=server_state,
        license_files=license_files,
        vendor_daemons=vendor_daemons,
        dead_threshold_hours=dead_threshold_hours,
        features=features,
        sessions=sessions,
    )


def write_csv(path: Path, fieldnames: list[str], rows: Iterable[dict[str, object]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        for row in rows:
            writer.writerow(row)


def generate_utilization_svg(report: LmstatReport, out_path: Path) -> None:
    """Генерирует наглядную SVG-диаграмму загрузки лицензий по всем feature."""
    features = sorted(
        report.features,
        key=lambda f: (-f.utilization_pct, -f.total, f.feature),
    )

    width = 800
    margin_left = 135
    margin_right = 195
    margin_top = 54
    margin_bottom = 58
    bar_h = 22
    row_gap = 12
    chart_w = width - margin_left - margin_right
    height = margin_top + len(features) * (bar_h + row_gap) + margin_bottom

    c_active_ok = "#2b6cb0"
    c_active_full = "#c53030"
    c_dead = "#742a2a"
    c_borderline = "#d69e2e"
    c_free = "#edf2f7"
    c_grid = "#cbd5e0"
    c_text = "#1a202c"
    c_muted = "#4a5568"

    parts: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" '
        f'width="{width}" height="{height}" font-family="Helvetica, Arial, sans-serif">',
        f'<rect width="{width}" height="{height}" fill="#ffffff"/>',
        f'<text x="{margin_left}" y="26" font-size="14" font-weight="bold" fill="{c_text}">'
        f"Загрузка лицензионного пула FlexNet (снимок {html.escape(report.snapshot_display)})</text>",
    ]

    # Вертикальная сетка процентов 0..100%
    grid_bottom = margin_top + len(features) * (bar_h + row_gap) - row_gap + 4
    for pct in (0, 25, 50, 75, 100):
        x = margin_left + chart_w * pct / 100
        parts.append(
            f'<line x1="{x:.1f}" y1="{margin_top - 6}" x2="{x:.1f}" y2="{grid_bottom}" '
            f'stroke="{c_grid}" stroke-width="1" stroke-dasharray="3,3"/>'
        )
        parts.append(
            f'<text x="{x:.1f}" y="{grid_bottom + 15}" font-size="10" fill="{c_muted}" '
            f'text-anchor="middle">{pct}%</text>'
        )

    for idx, feat in enumerate(features):
        y = margin_top + idx * (bar_h + row_gap)
        parts.append(
            f'<text x="{margin_left - 10}" y="{y + bar_h * 0.68:.1f}" font-size="11.5" '
            f'font-weight="bold" fill="{c_text}" text-anchor="end">{html.escape(feat.feature)}</text>'
        )

        # Фон (свободные лицензии)
        parts.append(
            f'<rect x="{margin_left}" y="{y}" width="{chart_w}" height="{bar_h}" '
            f'rx="3" fill="{c_free}" stroke="#cbd5e0" stroke-width="0.7"/>'
        )

        # Сегменты внутри полосы: активные + пограничные + мёртвые
        cur_x = float(margin_left)
        active_color = c_active_full if feat.available == 0 else c_active_ok
        segments = [
            (feat.active_sessions, active_color),
            (feat.borderline_weekend_sessions, c_borderline),
            (feat.dead_sessions, c_dead),
        ]
        for count, color in segments:
            if count <= 0:
                continue
            seg_w = chart_w * (count / feat.total)
            parts.append(
                f'<rect x="{cur_x:.2f}" y="{y}" width="{seg_w:.2f}" height="{bar_h}" '
                f'fill="{color}"/>'
            )
            cur_x += seg_w

        # Подпись справа
        pct_str = (
            f"{feat.utilization_pct:.0f}%"
            if feat.utilization_pct.is_integer()
            else f"{feat.utilization_pct:.1f}%"
        )
        note_parts = [f"{feat.in_use}/{feat.total} ({pct_str})"]
        if feat.dead_sessions:
            note_parts.append(f"мёртв.: {feat.dead_sessions}")
        if feat.borderline_weekend_sessions:
            note_parts.append(f"выходн. 23ч: {feat.borderline_weekend_sessions}")
        note = ", ".join(note_parts)
        parts.append(
            f'<text x="{margin_left + chart_w + 10}" y="{y + bar_h * 0.68:.1f}" '
            f'font-size="10.5" fill="{c_text}">{html.escape(note)}</text>'
        )

    # Легенда (равномерно по ширине полотна)
    legend_y = height - 16
    legend_items = [
        (c_active_ok, "Активные (есть резерв)"),
        (c_active_full, "Активные (пул 100%)"),
        (c_borderline, "Выходной (23 ч)"),
        (c_dead, "Мёртвые (>24 ч)"),
        (c_free, "Свободные"),
    ]
    lx = 60.0
    for color, label in legend_items:
        stroke = ' stroke="#a0aec0" stroke-width="0.7"' if color == c_free else ""
        parts.append(
            f'<rect x="{lx:.1f}" y="{legend_y - 9}" width="11" height="11" rx="2" fill="{color}"{stroke}/>'
        )
        parts.append(
            f'<text x="{lx + 15:.1f}" y="{legend_y}" font-size="10" fill="{c_muted}">'
            f"{html.escape(label)}</text>"
        )
        lx += len(label) * 5.9 + 30

    parts.append("</svg>")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(parts) + "\n", encoding="utf-8")


def export_results(report: LmstatReport, out_dir: Path) -> None:
    """Сохраняет CSV-таблицы, JSON-сводку и SVG-график."""
    out_dir.mkdir(parents=True, exist_ok=True)

    write_csv(
        out_dir / "feature_usage.csv",
        [
            "feature",
            "vendor",
            "version",
            "total",
            "in_use",
            "available",
            "utilization_pct",
            "active_sessions",
            "dead_sessions",
            "borderline_weekend_sessions",
            "weekend_sessions",
            "queued",
            "status",
        ],
        (asdict(f) for f in report.features),
    )

    write_csv(
        out_dir / "sessions.csv",
        [
            "feature",
            "vendor",
            "user",
            "host",
            "display",
            "version",
            "server",
            "port",
            "handle",
            "start_raw",
            "start_iso",
            "duration_hours",
            "duration_minutes",
            "duration_hm",
            "started_before_monday",
            "is_dead",
            "session_status",
            "queued",
        ],
        (asdict(s) for s in report.sessions),
    )

    flagged_sessions = sorted(
        (s for s in report.sessions if s.is_dead or s.started_before_monday),
        key=lambda s: -s.duration_minutes,
    )
    write_csv(
        out_dir / "dead_sessions.csv",
        [
            "feature",
            "vendor",
            "user",
            "host",
            "handle",
            "start_raw",
            "start_iso",
            "duration_hours",
            "duration_hm",
            "started_before_monday",
            "is_dead",
            "session_status",
        ],
        (
            {
                "feature": s.feature,
                "vendor": s.vendor,
                "user": s.user,
                "host": s.host,
                "handle": s.handle,
                "start_raw": s.start_raw,
                "start_iso": s.start_iso,
                "duration_hours": s.duration_hours,
                "duration_hm": s.duration_hm,
                "started_before_monday": s.started_before_monday,
                "is_dead": s.is_dead,
                "session_status": s.session_status,
            }
            for s in flagged_sessions
        ),
    )

    total_issued = sum(f.total for f in report.features)
    total_in_use = sum(f.in_use for f in report.features)
    total_available = sum(f.available for f in report.features)
    strict_dead = [s for s in flagged_sessions if s.is_dead]
    borderline = [s for s in flagged_sessions if not s.is_dead]

    summary = {
        "snapshot_iso": report.snapshot_iso,
        "snapshot_display": report.snapshot_display,
        "server_address": report.server_address,
        "server_state": report.server_state,
        "license_files": report.license_files,
        "vendor_daemons": report.vendor_daemons,
        "dead_threshold_hours": report.dead_threshold_hours,
        "totals": {
            "feature_count": len(report.features),
            "issued": total_issued,
            "in_use": total_in_use,
            "available": total_available,
            "utilization_pct": round(total_in_use / total_issued * 100, 2)
            if total_issued
            else 0.0,
            "exhausted_features": [f.feature for f in report.features if f.available == 0],
            "free_features": [f.feature for f in report.features if f.available > 0],
            "strict_dead_count": len(strict_dead),
            "borderline_weekend_count": len(borderline),
            "weekend_total_count": len(flagged_sessions),
            "reclaimable_strict": len(strict_dead),
            "reclaimable_all_weekend": len(flagged_sessions),
        },
        "features": [asdict(f) for f in report.features],
        "flagged_sessions": [asdict(s) for s in flagged_sessions],
    }
    (out_dir / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    generate_utilization_svg(report, out_dir / "utilization.svg")


def print_console_summary(report: LmstatReport) -> None:
    total_issued = sum(f.total for f in report.features)
    total_in_use = sum(f.in_use for f in report.features)
    total_available = sum(f.available for f in report.features)
    util = (total_in_use / total_issued * 100) if total_issued else 0.0

    print(f"=== Анализ lmstat ({report.snapshot_display}) ===")
    print(f"Сервер: {report.server_address} | {report.server_state}")
    print(
        f"Всего feature: {len(report.features)} | "
        f"Выдано: {total_issued} | Занято: {total_in_use} | "
        f"Свободно: {total_available} ({util:.2f}%)"
    )
    print()
    print(
        f"{'Feature':<16} {'Vendor':<9} {'Total':>5} {'InUse':>5} {'Avail':>5} "
        f"{'Util%':>7} {'Dead':>5} {'Wknd':>5} {'Status'}"
    )
    print("-" * 78)
    for f in report.features:
        print(
            f"{f.feature:<16} {f.vendor:<9} {f.total:>5} {f.in_use:>5} "
            f"{f.available:>5} {f.utilization_pct:>6.1f}% {f.dead_sessions:>5} "
            f"{f.weekend_sessions:>5} {f.status}"
        )

    flagged = sorted(
        (s for s in report.sessions if s.is_dead or s.started_before_monday),
        key=lambda s: -s.duration_minutes,
    )
    print()
    print(
        f"Сессии, начавшиеся до понедельника ({len(flagged)} шт.; "
        f"строго >{report.dead_threshold_hours:g} ч: "
        f"{sum(1 for s in flagged if s.is_dead)} шт.):"
    )
    for s in flagged:
        tag = "МЁРТВАЯ (>24ч)" if s.is_dead else "ПОГРАНИЧНАЯ (выходной, 23ч)"
        print(
            f"  - {s.user:<10} | {s.host:<12} | {s.feature:<14} | "
            f"{s.start_raw:<15} | {s.duration_hm:<8} ({s.duration_hours:>5.2f} ч) | {tag}"
        )


def main(argv: list[str] | None = None) -> int:
    base_dir = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(
        description="Парсинг FlexNet lmstat_output.txt и выявление «мёртвых» сессий."
    )
    parser.add_argument(
        "-i",
        "--input",
        type=Path,
        default=base_dir / "lmstat_output.txt",
        help="Путь к файлу вывода lmstat (по умолчанию lmstat_output.txt).",
    )
    parser.add_argument(
        "-o",
        "--out-dir",
        type=Path,
        default=base_dir / "results",
        help="Каталог для сохранения CSV, JSON и SVG (по умолчанию results/).",
    )
    parser.add_argument(
        "--now",
        type=str,
        default=None,
        help="Переопределить текущее время в формате 'YYYY-MM-DD HH:MM'.",
    )
    parser.add_argument(
        "--dead-hours",
        type=float,
        default=24.0,
        help="Порог длительности для «мёртвой» сессии в часах (по умолчанию 24).",
    )
    args = parser.parse_args(argv)

    now_dt = datetime.strptime(args.now, "%Y-%m-%d %H:%M") if args.now else None
    text = args.input.read_text(encoding="utf-8")
    report = parse_lmstat(text, now_override=now_dt, dead_threshold_hours=args.dead_hours)
    export_results(report, args.out_dir)
    print_console_summary(report)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
