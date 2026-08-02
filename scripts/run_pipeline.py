#!/usr/bin/env python3
"""
Rebuilds the DuckDB warehouse by running every .sql file in sql/00_schema
through sql/03_marts, in filename order.

Usage:
    python scripts/run_pipeline.py [--db warehouse.duckdb]
"""

from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

import duckdb

REPO_ROOT = Path(__file__).resolve().parents[1]
BUILD_STEPS = ["00_schema", "01_load", "02_staging", "03_marts"]


def run_sql_file(con: duckdb.DuckDBPyConnection, path: Path) -> None:
    con.execute(path.read_text(encoding="utf-8"))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", default="warehouse.duckdb", help="path to the DuckDB file")
    args = parser.parse_args()

    db_path = (REPO_ROOT / args.db).resolve()
    if db_path.exists():
        db_path.unlink()

    con = duckdb.connect(str(db_path))
    # Relative paths inside the SQL files resolve against the repository root.
    con.execute(f"set file_search_path = '{REPO_ROOT}'")

    for step in BUILD_STEPS:
        files = sorted((REPO_ROOT / "sql" / step).glob("*.sql"))
        if not files:
            print(f"no .sql files found in sql/{step}", file=sys.stderr)
            return 1
        for path in files:
            started = time.perf_counter()
            try:
                run_sql_file(con, path)
            except duckdb.Error as exc:
                print(f"FAILED {step}/{path.name}\n{exc}", file=sys.stderr)
                return 1
            elapsed = (time.perf_counter() - started) * 1000
            print(f"  {step}/{path.name:<40} {elapsed:>7.0f} ms")

    row_counts = con.execute("""
        select schema_name, table_name, estimated_size
        from duckdb_tables()
        where schema_name in ('raw', 'marts')
        order by schema_name, table_name
    """).fetchall()

    print("\nTable row counts")
    for schema, table, rows in row_counts:
        print(f"  {schema}.{table:<28} {rows:>9,}")

    con.close()
    print(f"\nWarehouse built at {db_path.relative_to(REPO_ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
