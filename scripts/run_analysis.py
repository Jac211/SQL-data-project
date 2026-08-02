#!/usr/bin/env python3
"""
Runs every query in sql/04_analysis against the warehouse, writes the result to
analysis/output/<query>.csv and prints the first few rows.

Each file must contain exactly one SELECT statement.

Usage:
    python scripts/run_analysis.py [--query 05_rfm_segmentation] [--rows 8]
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import duckdb

REPO_ROOT = Path(__file__).resolve().parents[1]
ANALYSIS_DIR = REPO_ROOT / "sql" / "04_analysis"
OUTPUT_DIR = REPO_ROOT / "analysis" / "output"


def format_value(value, width: int) -> str:
    text = "" if value is None else str(value)
    if len(text) > width:
        text = text[: width - 1] + "…"
    return text.ljust(width)


def print_preview(columns, rows, limit: int) -> None:
    if not rows:
        print("    (no rows)")
        return
    widths = [
        min(max(len(col), *(len(str(row[i])) for row in rows[:limit])), 22)
        for i, col in enumerate(columns)
    ]
    print("    " + "  ".join(format_value(col, w) for col, w in zip(columns, widths)))
    print("    " + "  ".join("-" * w for w in widths))
    for row in rows[:limit]:
        print("    " + "  ".join(format_value(v, w) for v, w in zip(row, widths)))
    if len(rows) > limit:
        print(f"    ... {len(rows) - limit:,} more rows")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", default="warehouse.duckdb")
    parser.add_argument("--query", help="run a single query by filename stem")
    parser.add_argument("--rows", type=int, default=6, help="preview rows to print")
    args = parser.parse_args()

    db_path = REPO_ROOT / args.db
    if not db_path.exists():
        print(f"{args.db} not found - run 'make build' first", file=sys.stderr)
        return 1

    files = sorted(ANALYSIS_DIR.glob("*.sql"))
    if args.query:
        files = [f for f in files if f.stem == args.query]
        if not files:
            print(f"no analysis query named {args.query}", file=sys.stderr)
            return 1

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    con = duckdb.connect(str(db_path), read_only=True)

    for path in files:
        statement = path.read_text(encoding="utf-8").strip().rstrip(";")
        print(f"\n{path.stem}")
        try:
            result = con.execute(statement)
            columns = [d[0] for d in result.description]
            rows = result.fetchall()
        except duckdb.Error as exc:
            print(f"FAILED {path.name}\n{exc}", file=sys.stderr)
            return 1

        out_path = OUTPUT_DIR / f"{path.stem}.csv"
        con.execute(
            f"copy ({statement}) to '{out_path}' (format csv, header true)"
        )
        print_preview(columns, rows, args.rows)
        print(f"    -> {out_path.relative_to(REPO_ROOT)} ({len(rows):,} rows)")

    con.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
