# Case 10 — Sales and payment reconciliation

The focus is a reproducible local load and three business reports at the correct grain.

## 1. Obtain the data

Download the Brazilian E-Commerce Public Dataset by Olist from [Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce). Put these five CSVs in `files/`, or pass `--data-dir` to the loader.

- `olist_customers_dataset.csv`
- `olist_products_dataset.csv`
- `olist_orders_dataset.csv`
- `olist_order_items_dataset.csv`
- `olist_order_payments_dataset.csv`

## 2. Prepare the local environment

Use Docker Compose. The following commands are for PowerShell. Replace the example value with a local PostgreSQL password.

```powershell
$env:POSTGRES_PASSWORD = 'YOUR_PASSWORD'
docker compose up -d
docker compose exec -T postgres pg_isready -U olist -d olist
```

Replace `YOUR_PASSWORD` with a local PostgreSQL password before starting the services.

The container is published on `127.0.0.1:5433` by default to avoid conflicts with a local PostgreSQL server on port 5432. If port 5433 is also unavailable, set `$env:POSTGRES_PORT = '5434'` before starting Compose. The pipeline runs in a Linux container, avoiding native PostgreSQL DLL loading restrictions on Windows. To use an existing PostgreSQL instance, set `DATABASE_URL` to its connection string instead. Use a database dedicated to this challenge because each load replaces the five tables in the `olist` schema.

## 3. Load, query and export

```powershell
docker compose --profile tools run --rm pipeline load
docker compose --profile tools run --rm pipeline export
```

The export writes `results/monthly_sales.csv`, `results/top_categories.csv` and `results/payment_exceptions.csv`. The source row counts, measured quality issues and failed runs are logged to `logs/pipeline.log`, with a run ID and exit code 1 on processing failure.

Query the same views directly:

```sql
SELECT * FROM olist.monthly_sales ORDER BY month, customer_state;
SELECT * FROM olist.top_categories ORDER BY month, category_rank;
SELECT * FROM olist.payment_exceptions ORDER BY order_id;
SELECT * FROM olist.data_quality;
```

## 4. Verify correctness and reruns

Run the SQL test after an initial load. Its fictional fixture is rolled back at the end.

```powershell
Get-Content -Raw tests/smoke.sql | docker compose exec -T postgres psql -U olist -d olist -v ON_ERROR_STOP=1
```

- Two items and two payments on the same order sum to 35.00 on each side. The order should stay out of the report, guarding against multiplication when joining the two sources.
- A difference of 0.01 stays out. A difference of 0.02 on a shipped order is flagged, and a canceled order with no payment gets its own reason.
- Delivered orders in the fixture sum to 44.00 before freight, with a ticket of 22.00 and a single uncategorized ranking row.

To check idempotence, compare ordered exports across two complete loads:

```powershell
docker compose --profile tools run --rm pipeline load
docker compose --profile tools run --rm pipeline export --output-dir results
docker compose --profile tools run --rm pipeline load
$checkDir = "results/olist-rerun-" + [guid]::NewGuid().ToString("N")
docker compose --profile tools run --rm pipeline export --output-dir $checkDir
foreach ($file in Get-ChildItem results -Filter *.csv) {
    $first = (Get-FileHash -LiteralPath $file.FullName).Hash
    $second = (Get-FileHash -LiteralPath (Join-Path $checkDir $file.Name)).Hash
    if ($first -ne $second) { throw "Rerun changed $($file.Name)" }
}
```

Check the committed row counts in the log as well. To verify recovery, use a separate copy of the input with a repeated primary key, check the failed exit status, and compare a new export with the previous successful run.

## Decisions and observed data quality

### Solution Architecture

![alt text](Arquitetura.svg)

### Architecture overview

The solution follows an **ELT (Extract, Load, and Transform) architecture**, using Python, PostgreSQL, SQL, and Docker.

| Layer | Responsibility |
| --- | --- |
| Data sources | Provide customer, product, order, item, and payment data. |
| Extract and load | Read, validate, and load CSV files efficiently. |
| Data storage | Store structured data and ensure data integrity. |
| Transform | Apply business rules, calculate metrics, and identify financial discrepancies. |
| Business outputs | Provide reliable reports for business decisions. |

### Key architectural principles

- **Simplicity:** Avoid unnecessary architectural complexity.
- **Reproducibility:** Provide a consistent execution environment.
- **Atomicity:** Prevent partially loaded data.
- **Idempotency:** Prevent duplicate records during repeated executions.
- **Data integrity:** Enforce database constraints.
- **Efficiency:** Use streaming and bulk loading.
- **Traceability:** Track pipeline executions and errors.
- **Consistency:** Control concurrent operations.

**Atomic snapshot.** The files represent a full snapshot. Streaming COPY into typed tables keeps memory use bounded and primary and foreign keys catch structural problems. A transactional truncate and reload makes identical reruns reproducible and restores the previous snapshot on failure. Advisory locks serialize loads and prevent reports from mixing snapshots. The trade-off is that loading can block queries. For larger or more frequent arrivals, consider staging, validation before publication, and incremental merges with a defined deletion policy.

**Reconciliation grain.** Items and payments each have a composite key and may both occur several times per order. Aggregating them separately produces one comparison per order. A direct join would repeat each side's amounts. A source-level check computed order totals independently from the CSVs using decimal arithmetic. The SQL fixture encodes this decision and the one-cent boundary.

| Source or quality measure | Observed from CSVs |
| --- | ---: |
| Customers | 99,441 |
| Products | 32,951 |
| Orders | 99,441 |
| Items | 112,650 |
| Payments | 103,886 |
| Products without category | 610 |
| Orders without items | 775 |
| Orders without payments | 1 |
| Orders with a payment difference greater than 0.01 | 1,075 |

Blank categories appear as `uncategorized`, and category ties use ascending category name under PostgreSQL's C collation. An order without items contributes zero and still counts toward the ticket if delivered. An absent payment remains null, while an explicit zero payment is compared normally. Monetary fields use fixed-point decimals. A malformed row, duplicate key or invalid reference fails the snapshot. The loader keeps only columns required by the reports.

## Validation status and submission

The CSV counts and reconciliation totals were checked independently. The Python loader, PostgreSQL queries, smoke test and rerun comparison still need to be run in an environment with a working Python installation and PostgreSQL. The results directory should contain the three verified exports before submission.

AI assisted with the first draft of the loader, SQL and test fixture. Use the verification steps above to review the implementation. Before submitting, record the actual time spent and the decisions you personally tested. Record the English walkthrough using the fictional test scenario or another fixture distinct from the challenge example. Demonstrate the load, expected versus actual results and the relevant SQL. Include the repository URL, full commit hash and accessible video URL in the submission.

## Submission details

- **Case:** Case 10 — Sales and payment reconciliation.
- **Focus:** A reproducible local data load and three business reports: monthly sales, top categories and payment exceptions.
- **Approximate time spent:** 2 hours and 40 minutes.
- **Repository:** [elton-datasc/desafio-tecnico10-eltonsilva](https://github.com/elton-datasc/desafio-tecnico10-eltonsilva).
- **Commit to evaluate:** [bf2fa40c458cdf21c910406b7a40e670df3d7051](https://github.com/elton-datasc/desafio-tecnico10-eltonsilva/commit/bf2fa40c458cdf21c910406b7a40e670df3d7051).
- **Video walkthrough:** [Watch the video](https://1drv.ms/v/c/2d5629b4ecf7113e/IQAbpGDqthikQpb6ROJtL0LTAS9a8mHvdm6Wz2TnJmxaOEE?e=ZhMwa2). [Alternative: Video_link](https://1drv.ms/f/c/2d5629b4ecf7113e/IgBUUhsWPgqPQJ1yPelsvxUkAYRPb6FXjBEi-71Jofzw2o4?e=cB5and).
- **Execution note:** Set the PostgreSQL password in PowerShell before starting the solution: `$env:POSTGRES_PASSWORD = 'YOUR_PASSWORD'`, replacing `YOUR_PASSWORD` with your local password.
