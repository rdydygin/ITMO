"""Модульные тесты для парсера lmstat_output.txt (Практика 2.1)."""

from __future__ import annotations

import csv
import json
import tempfile
import unittest
from pathlib import Path

from parse_lmstat import export_results, parse_lmstat

BASE_DIR = Path(__file__).resolve().parent
INPUT_FILE = BASE_DIR / "lmstat_output.txt"


class TestParseLmstat(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.raw_text = INPUT_FILE.read_text(encoding="utf-8")
        cls.report = parse_lmstat(cls.raw_text)

    def test_snapshot_and_server_metadata(self) -> None:
        self.assertEqual(self.report.snapshot_iso, "2026-07-27 09:00")
        self.assertEqual(self.report.server_address, "27000@license-server.example.com")
        self.assertEqual(set(self.report.vendor_daemons.keys()), {"snpslmd", "cdslmd", "saltd"})
        self.assertEqual(len(self.report.license_files), 3)

    def test_feature_counts_and_totals(self) -> None:
        self.assertEqual(len(self.report.features), 10)
        by_name = {f.feature: f for f in self.report.features}

        self.assertEqual(sum(f.total for f in self.report.features), 94)
        self.assertEqual(sum(f.in_use for f in self.report.features), 76)
        self.assertEqual(sum(f.available for f in self.report.features), 18)
        self.assertEqual(len(self.report.sessions), 76)

        exhausted = {f.feature for f in self.report.features if f.available == 0}
        self.assertEqual(
            exhausted,
            {"Xcelium", "PrimeTime", "Virtuoso", "DesignCompiler", "Genus"},
        )

        with_free = {f.feature for f in self.report.features if f.available > 0}
        self.assertEqual(
            with_free,
            {"VCS", "Calibre", "Innovus", "Questa", "SpyGlass"},
        )

        self.assertEqual(by_name["VCS"].available, 2)
        self.assertEqual(by_name["Innovus"].available, 8)
        self.assertEqual(by_name["Calibre"].available, 3)

    def test_dead_and_weekend_sessions(self) -> None:
        weekend = [s for s in self.report.sessions if s.started_before_monday]
        strict_dead = [s for s in self.report.sessions if s.is_dead]

        self.assertEqual(len(weekend), 6)
        self.assertEqual(len(strict_dead), 5)

        by_user = {s.user: s for s in weekend}
        self.assertEqual(
            set(by_user.keys()),
            {"lebedev", "sokolov", "pavlov", "mironov", "ilyina", "vasilieva"},
        )

        # Точные длительности относительно Mon 7/27/2026 09:00
        self.assertEqual(by_user["mironov"].duration_minutes, 64 * 60 + 40)
        self.assertTrue(by_user["mironov"].is_dead)

        self.assertEqual(by_user["lebedev"].duration_minutes, 63 * 60 + 30)
        self.assertTrue(by_user["lebedev"].is_dead)

        self.assertEqual(by_user["sokolov"].duration_minutes, 62 * 60 + 45)
        self.assertTrue(by_user["sokolov"].is_dead)

        self.assertEqual(by_user["ilyina"].duration_minutes, 48 * 60)
        self.assertTrue(by_user["ilyina"].is_dead)

        self.assertEqual(by_user["pavlov"].duration_minutes, 46 * 60)
        self.assertTrue(by_user["pavlov"].is_dead)

        # Пограничная сессия воскресенья (ровно 23 ч 00 мин)
        self.assertEqual(by_user["vasilieva"].duration_minutes, 23 * 60)
        self.assertFalse(by_user["vasilieva"].is_dead)
        self.assertEqual(by_user["vasilieva"].session_status, "borderline_weekend")

    def test_export_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = Path(tmp)
            export_results(self.report, out_dir)

            for fname in (
                "feature_usage.csv",
                "sessions.csv",
                "dead_sessions.csv",
                "summary.json",
                "utilization.svg",
            ):
                self.assertTrue((out_dir / fname).is_file(), f"Missing {fname}")

            with (out_dir / "feature_usage.csv").open(encoding="utf-8") as f:
                rows = list(csv.DictReader(f))
            self.assertEqual(len(rows), 10)

            with (out_dir / "sessions.csv").open(encoding="utf-8") as f:
                rows = list(csv.DictReader(f))
            self.assertEqual(len(rows), 76)

            with (out_dir / "dead_sessions.csv").open(encoding="utf-8") as f:
                rows = list(csv.DictReader(f))
            self.assertEqual(len(rows), 6)

            summary = json.loads((out_dir / "summary.json").read_text(encoding="utf-8"))
            self.assertEqual(summary["totals"]["strict_dead_count"], 5)
            self.assertEqual(summary["totals"]["weekend_total_count"], 6)


if __name__ == "__main__":
    unittest.main()
