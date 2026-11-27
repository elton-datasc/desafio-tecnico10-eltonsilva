import argparse
import csv
import logging
import os
from pathlib import Path
from uuid import uuid4

import psycopg
from psycopg import sql
from psycopg.conninfo import make_conninfo


ROOT = Path(__file__).resolve().parent
SOURCES = {
    "customers": ("customers", "customer_id customer_state"),
    "products": ("products", "product_id product_category_name"),
    "orders": (
        "orders", "order_id customer_id order_status order_purchase_timestamp"
    ),
    "items": ("order_items", "order_id order_item_id product_id price freight_value"),
    "payments": ("order_payments", "order_id payment_sequential payment_value"),
}
REPORTS = {
    "monthly_sales": "SELECT * FROM olist.monthly_sales ORDER BY month, customer_state",
    "top_categories": "SELECT * FROM olist.top_categories ORDER BY month, category_rank",
    "payment_exceptions": "SELECT * FROM olist.payment_exceptions ORDER BY order_id",
}
LOGGER = logging.getLogger(__name__)


def connect():
    if os.environ.get("DATABASE_URL"):
        return psycopg.connect(os.environ["DATABASE_URL"])

    connection_options = {
        "host": os.environ.get("PGHOST", "127.0.0.1"),
        "port": os.environ.get("PGPORT", os.environ.get("POSTGRES_PORT", "5433")),
        "dbname": os.environ.get("PGDATABASE", "olist"),
        "user": os.environ.get("PGUSER", "olist"),
    }
    password = os.environ.get("PGPASSWORD", os.environ.get("POSTGRES_PASSWORD"))
    if password is not None:
        connection_options["password"] = password
    return psycopg.connect(make_conninfo(**connection_options))


def copy_source(cursor, table, path, columns):
    statement = sql.SQL("COPY olist.{} ({}) FROM STDIN").format(
        sql.Identifier(table),
        sql.SQL(", ").join(map(sql.Identifier, columns)),
    )
    count = 0
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source, strict=True)
        if not set(columns).issubset(reader.fieldnames or ()):
            raise ValueError(f"{path.name}: missing required columns")
        with cursor.copy(statement) as copy:
            for row in reader:
                if None in row or None in row.values():
                    raise ValueError(f"{path.name}:{reader.line_num}: malformed row")
                values = [row[column].strip() or None for column in columns]
                if any(value is None and column != "product_category_name"
                       for column, value in zip(columns, values)):
                    raise ValueError(f"{path.name}:{reader.line_num}: blank required value")
                copy.write_row(values)
                count += 1
    return count


def load(data_dir):
    counts = {}
    with connect() as connection, connection.cursor() as cursor:
        cursor.execute("SELECT pg_advisory_xact_lock(164227, 10)")
        cursor.execute((ROOT / "sql/schema.sql").read_text(encoding="utf-8"))
        cursor.execute("""
            TRUNCATE olist.customers, olist.products, olist.orders,
                     olist.items, olist.payments
        """)
        for table, (file_stem, column_names) in SOURCES.items():
            path = data_dir / f"olist_{file_stem}_dataset.csv"
            counts[table] = copy_source(cursor, table, path, column_names.split())
            LOGGER.info("source=%s staged_rows=%d", path.name, counts[table])
        cursor.execute((ROOT / "sql/reports.sql").read_text(encoding="utf-8"))
        cursor.execute("SELECT * FROM olist.data_quality")
        quality = dict(zip((column.name for column in cursor.description), cursor.fetchone()))
    return counts, quality


def export_reports(output_dir):
    output_dir.mkdir(parents=True, exist_ok=True)
    counts = {}
    with connect() as connection, connection.cursor() as cursor:
        # Share the load lock so an export cannot straddle two snapshots.
        cursor.execute("SELECT pg_advisory_xact_lock_shared(164227, 10)")
        for name, query in REPORTS.items():
            cursor.execute(query)
            with (output_dir / f"{name}.csv").open("w", encoding="utf-8", newline="") as output:
                writer = csv.writer(output)
                writer.writerow(column.name for column in cursor.description)
                writer.writerows(cursor)
            counts[name] = cursor.rowcount
    return counts


def main():
    parser = argparse.ArgumentParser(description="Load Olist CSVs or export reports.")
    parser.add_argument("command", choices=("load", "export"))
    parser.add_argument("--data-dir", type=Path, default=ROOT / "files")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "results")
    args = parser.parse_args()

    run_id = uuid4().hex
    log_dir = ROOT / "logs"
    log_dir.mkdir(exist_ok=True)
    logging.basicConfig(
        level=logging.INFO,
        format=f"%(asctime)s %(levelname)s run={run_id} %(message)s",
        handlers=[logging.StreamHandler(), logging.FileHandler(log_dir / "pipeline.log")],
    )
    LOGGER.info("command=%s status=started", args.command)
    try:
        if args.command == "load":
            counts, quality = load(args.data_dir)
            LOGGER.info("status=committed counts=%s quality=%s", counts, quality)
        else:
            LOGGER.info("status=exported counts=%s", export_reports(args.output_dir))
    except Exception:
        LOGGER.exception("command=%s status=failed", args.command)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
