#!/usr/bin/env python3
"""
Runs the assertions in sql/05_tests against the warehouse.

Each test query returns the rows that violate it, so an empty result is a pass.
A test file whose header contains "-- severity: warn" is reported but does not
fail the run.

Usage:
    python scripts/run_tests.py [--verbose]
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import duckdb

REPO_ROOT = Path(__file__).resolve().parents[1]
TEST_DIR = REPO_ROOT / "sql" / "05_tests"
MAX_SHOWN = 5


def severity_of(sql: str) -> str:
    for line in sql.splitlines():
        if not line.strip().startswith("--"):
            break
        if "severity: warn" in line:
            return "warn"
    return "error"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", default="warehouse.duckdb")
    parser.add_argument("--verbose", action="store_true", help="list every failing row")
    args = parser.parse_args()

    db_path = REPO_ROOT / args.db
    if not db_path.exists():
        print(f"{args.db} not found - run 'make build' first", file=sys.stderr)
        return 1

    con = duckdb.connect(str(db_path), read_only=True)
    failures = 0
    warnings = 0

    for path in sorted(TEST_DIR.glob("*.sql")):
        sql = path.read_text(encoding="utf-8")
        severity = severity_of(sql)
        try:
            rows = con.execute(sql.strip().rstrip(";")).fetchall()
        except duckdb.Error as exc:
            print(f"ERROR  {path.name}\n{exc}", file=sys.stderr)
            failures += 1
            continue

        if not rows:
            print(f"pass   {path.stem}")
            continue

        # Group the violations by the check that produced them.
        by_check: dict[str, list] = {}
        for row in rows:
            by_check.setdefault(row[0], []).append(row)

        label = "WARN  " if severity == "warn" else "FAIL  "
        if severity == "warn":
            warnings += 1
        else:
            failures += 1
        print(f"{label} {path.stem}  ({len(rows)} violating rows)")
        for check, check_rows in by_check.items():
            print(f"         {check}: {len(check_rows)}")
            shown = check_rows if args.verbose else check_rows[:MAX_SHOWN]
            for row in shown:
                print(f"           key={row[1]}  {row[2]}")
            if not args.verbose and len(check_rows) > MAX_SHOWN:
                print(f"           ... {len(check_rows) - MAX_SHOWN} more")

    con.close()
    print()
    if failures:
        print(f"{failures} test file(s) failed, {warnings} warning(s)")
        return 1
    print(f"all tests passed ({warnings} warning(s))")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
