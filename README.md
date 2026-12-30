# Public Transport Data Warehouse

[![CI](https://github.com/SaurabhRajendra7584/public-transport-data-warehouse/actions/workflows/ci.yml/badge.svg)](https://github.com/SaurabhRajendra7584/public-transport-data-warehouse/actions/workflows/ci.yml)

A portfolio-ready ELT project for turning public-transport trip records into tested route and service-day analytics. It includes a local, dependency-free reference pipeline, a dbt warehouse project for BigQuery, and a detailed delivery roadmap.

## Status: what is real and what is not

| Part | State |
|---|---|
| Local standard-library pipeline | Runs; tested in CI |
| dbt project | Parsed in CI; model logic tested on DuckDB after translating the SQL with sqlglot |
| BigQuery and GCS | Never run: no project is provisioned, so `dbt build` and the external table SQL are untested on real BigQuery |
| Ingestion scheduling, dashboards, alerts | Planned only |

## What it answers

- Which routes have the highest arrival delays?
- What share of trips arrive within five minutes of schedule?
- How do trip volume, passenger counts, and service reliability change by day?

## Architecture

```text
Licensed public CSV / API
          |
          v
Google Cloud Storage (immutable raw files, date-partitioned)
          |
          v
BigQuery external/raw table --> dbt staging + quality tests
                                      |
                                      v
                           incremental route/day mart
                           (partitioned, clustered)
                                      |
                                      v
                         BI / scheduled SQL analysis
```

The local Python runner demonstrates the same contract and business metrics without requiring Google Cloud credentials.

## Quick start (local)

Requires Python 3.10 or newer; no third-party packages are needed.

```powershell
python -m pipeline run --input data\sample\trips.csv --output data\output
python -m unittest discover -s tests -v
```

The SQL test is skipped unless `duckdb` and `sqlglot` are installed.

### Sample output

Produced by running the command above on `data/sample/trips.csv` (synthetic, 5 rows):

`gold/route_service_daily.csv`

| service_date | route_id | trip_count | total_passengers | total_fare | average_arrival_delay_minutes | on_time_percentage |
|---|---|---|---|---|---|---|
| 2025-01-15 | R1 | 3 | 50 | 8.00 | 6.33 | 66.67 |
| 2025-01-15 | R2 | 1 | 8 | 2.50 | -1.0 | 100.0 |

`silver/rejected.csv` (selected columns)

| source_row | reason | trip_id | passenger_count |
|---|---|---|---|
| 6 | passenger_count must be zero or greater | T005 | -1 |

Outputs:

- `bronze/trips.csv` — preserved copy of the input.
- `silver/trips.csv` — normalized, validated trips and calculated arrival delay.
- `silver/rejected.csv` — rejected rows with source row and validation reason.
- `gold/route_service_daily.csv` — daily route KPIs.
- `manifest.json` — run ID and source/accepted/rejected/aggregate counts.

The demo data is synthetic. Select and document a licensed public source before a real ingestion; no production dataset or Google Cloud project is included.

## Run dbt on BigQuery

Requirements: a configured Google Cloud project, billing, BigQuery permissions, and dbt with the BigQuery adapter.

1. Copy `profiles.yml.example` to `~/.dbt/profiles.yml` and set your project, dataset, and location.
2. Create the raw external table using `infra/bigquery/01_external_table.sql`, replacing the sample GCS URI and table names.
3. Install dbt and run (`build` creates the models and then tests them):

```powershell
python -m pip install dbt-bigquery
dbt debug --project-dir dbt
dbt build --project-dir dbt
```

Credentials should come from Application Default Credentials or a supported secure profile method; never put service-account keys in this repository.

## Project layout

```text
pipeline/                    Standard-library local reference ETL
tests/                       Unit and end-to-end tests
data/sample/                 Synthetic example trips
dbt/models/staging/          Typed trips and an invalid-row review model
dbt/models/marts/            Incremental route/day fact table
dbt/models/schema.yml        dbt data-quality tests and documentation
infra/bigquery/              Raw external table setup
docs/PROJECT_PLAN.md         Detailed requirements, phases, and acceptance criteria
```

## Data model

The mart grain is one row per `service_date` and `route_id`. It includes trip count, total passengers, total fare, average arrival delay, on-time trip count, and on-time percentage. On-time is defined as arrival delay <= 5 minutes. An overnight arrival belongs to the service date on which the trip departed. Delay is the nearest-day difference between actual and scheduled arrival, which assumes the true delay is within 12 hours either way.

The warehouse models differ from the local runner in two ways: for duplicate trip IDs the local runner keeps the first valid row in the file, while the models keep the latest by service date and arrival time (a table has no file order); and BigQuery's `PARSE_TIME` may accept some times, such as `8:00`, that the local runner rejects.

## Ideal project roadmap

1. Choose a licensed, stable public dataset and record its schema, refresh cadence, license, and service-day/time-zone semantics.
2. Land original files in GCS with source URL, ingestion timestamp, checksum, and date/run partition; make ingestion idempotent.
3. Expose raw files as BigQuery external tables, then materialize typed dbt staging models.
4. Add dbt tests for required values, valid ranges, uniqueness, accepted route keys, and source-to-mart reconciliation.
5. Build incremental, date-partitioned and route-clustered marts, with a documented late-arriving-data window.
6. Publish dashboards or saved SQL queries for punctuality, volume, ridership, and fare trends.
7. Add freshness/failure alerts, cost budgets, CI, access controls, retention, and replay/backfill procedures.

## Privacy, licensing, and costs

Only synthetic records are checked in. Verify the source license and remove personal or vehicle-identifying information where required. BigQuery and GCS are paid services; use partition filters, dry runs, budget alerts, and lifecycle rules.

## License

MIT. See [LICENSE](LICENSE).
