"""Runs the dbt model SQL on DuckDB, translated from the BigQuery dialect with sqlglot.

This checks the model logic against the local runner. It is not a substitute for
running the models on BigQuery. Skipped when duckdb and sqlglot are not installed.
"""

import csv
import importlib.util
import re
import tempfile
import unittest
from pathlib import Path

from pipeline.core import INPUT_COLUMNS, transform

ROOT = Path(__file__).resolve().parents[1]
HAS_ENGINE = all(importlib.util.find_spec(name) for name in ("duckdb", "sqlglot"))


def model_sql(path: str) -> str:
    """Strip the dbt Jinja (full-refresh form) and translate to DuckDB SQL."""
    import sqlglot

    sql = (ROOT / "dbt" / "models" / path).read_text(encoding="utf-8")
    sql = re.sub(r"\{% if is_incremental\(\) %\}.*?\{% endif %\}", "", sql, flags=re.DOTALL)
    sql = re.sub(r"\{\{\s*config\(.*?\)\s*\}\}", "", sql, flags=re.DOTALL)
    sql = re.sub(r"\{\{\s*source\('raw_transport', 'trips'\)\s*\}\}", "raw_trips", sql)
    sql = re.sub(r"\{\{\s*ref\('(\w+)'\)\s*\}\}", r"\1", sql)
    # sqlglot does not translate the SAFE. prefix; DuckDB spells it TRY_STRPTIME.
    sql = sql.replace("safe.parse_time(", "parse_time(")
    translated = sqlglot.transpile(sql, read="bigquery", write="duckdb")[0]
    return translated.replace("STRPTIME(", "TRY_STRPTIME(")


@unittest.skipUnless(HAS_ENGINE, "duckdb and sqlglot are not installed")
class DbtSqlTests(unittest.TestCase):
    def test_models_agree_with_local_runner(self) -> None:
        import duckdb

        sample = (ROOT / "data" / "sample" / "trips.csv").read_text(encoding="utf-8").strip()
        extra = [
            "T001,2025-01-15,R1,08:00,08:02,08:30,08:34,12,2.50",  # duplicate
            "B001,2025-02-30,R1,08:00,08:02,08:30,08:34,12,2.50",  # impossible date
            "B002,2025-01-15,R1,08:00,08:02,08:30,later,12,2.50",  # malformed time
            "B004,2025-01-15,R1,08:00,08:02,08:30,08:34,-2,2.50",
            "B004,2025-01-15,R1,08:00,08:02,08:30,08:34,2,2.50",  # valid after invalid
            "N001,2025-01-15,N1,23:50,00:05,00:10,00:25,4,2.50",  # across midnight
        ]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "trips.csv"
            source.write_text("\n".join([sample, *extra]) + "\n", encoding="utf-8")
            manifest = transform(source, root / "out")
            with (root / "out" / "gold" / "route_service_daily.csv").open(newline="", encoding="utf-8") as f:
                gold = list(csv.DictReader(f))
            with source.open(newline="", encoding="utf-8") as f:
                rows = [tuple(row[c] for c in INPUT_COLUMNS) for row in csv.DictReader(f)]

        db = duckdb.connect()
        db.execute(f"create table raw_trips ({', '.join(f'{c} varchar' for c in INPUT_COLUMNS)})")
        db.executemany(f"insert into raw_trips values ({', '.join('?' * len(INPUT_COLUMNS))})", rows)
        for name, path in (
            ("stg_transit_trips", "staging/stg_transit_trips.sql"),
            ("rejected_transit_trips", "staging/rejected_transit_trips.sql"),
            ("fct_route_service_daily", "marts/fct_route_service_daily.sql"),
        ):
            db.execute(f"create view {name} as {model_sql(path)}")

        count = "select count(*) from "
        self.assertEqual(db.execute(count + "stg_transit_trips").fetchone()[0], manifest["accepted_rows"])
        self.assertEqual(db.execute(count + "rejected_transit_trips").fetchone()[0], manifest["rejected_rows"])
        mart = db.execute(
            "select route_id, trip_count, total_passengers, total_fare,"
            " average_arrival_delay_minutes, on_time_percentage"
            " from fct_route_service_daily order by service_date, route_id"
        ).fetchall()
        self.assertEqual(
            [(r[0], r[1], r[2], float(r[3]), float(r[4]), float(r[5])) for r in mart],
            [
                (
                    g["route_id"],
                    int(g["trip_count"]),
                    int(g["total_passengers"]),
                    float(g["total_fare"]),
                    float(g["average_arrival_delay_minutes"]),
                    float(g["on_time_percentage"]),
                )
                for g in gold
            ],
        )


if __name__ == "__main__":
    unittest.main()
