# Real Estate Reports

Generate CSV reports and simple charts from a PostgreSQL database using Python, Pandas, SQLAlchemy, and Matplotlib.

## Project structure

- `01_schema.sql` — Database schema (agents, buyers, properties, transactions) and indexes
- `02_seed_data.sql` — Seed/sample data
- `03_views_and_reports.sql` — Views and example report queries (e.g., `high_demand_areas`, `price_trends_monthly`)
- `scripts/reports.py` — Python script to run reports and export outputs
- `requirements.txt` — Python dependencies
- `reports_output/` — Generated CSVs and charts (created at runtime)

## Prerequisites

- macOS with:
  - Docker Desktop installed and running
  - Python 3.11+ (tested with 3.12)

## Quick start (Docker Postgres)

This spins up Postgres in Docker on host port 5433, loads the SQL files, and runs the report script.

```zsh
# 1) From the project root
cd "/Users/sohampal/Desktop/uni studies/Internship /Remote/Elevate Labs/Project"

# 2) Create a Python venv and install dependencies (first time only)
python3 -m venv .venv
./.venv/bin/python -m pip install -U pip setuptools wheel
./.venv/bin/pip install -r requirements.txt

# 3) Start PostgreSQL in Docker (port 5433)
docker run -d \
  --name elevate-postgres \
  -e POSTGRES_USER=postgres \
  -e POSTGRES_PASSWORD=postgres \
  -e POSTGRES_DB=postgres \
  -p 5433:5432 \
  postgres:16

# Wait for DB to be ready (optional helper)
for i in {1..30}; do docker exec elevate-postgres pg_isready -U postgres >/dev/null 2>&1 && echo READY && break; sleep 1; done

# 4) Load SQL files
cat "01_schema.sql" | docker exec -i elevate-postgres psql -U postgres -d postgres -v ON_ERROR_STOP=1
cat "02_seed_data.sql" | docker exec -i elevate-postgres psql -U postgres -d postgres -v ON_ERROR_STOP=1 || true
cat "03_views_and_reports.sql" | docker exec -i elevate-postgres psql -U postgres -d postgres -v ON_ERROR_STOP=1

# 5) Run the report script (generates CSVs and charts under reports_output/)
DATABASE_URL="postgresql+psycopg2://postgres:postgres@localhost:5433/postgres" \
  ./.venv/bin/python scripts/reports.py
```

Notes:
- Step 4 seeds data; the seed file may be re-run safely by recreating the container, or you can ignore duplicate key errors (they’re harmless for demos).
- The script reads from view `price_trends_monthly` for monthly listing averages and from `high_demand_areas`. It also computes "top 10 price changes" using `transactions` and `properties` (closed sales). If there are no closed transactions in the seed data, that CSV may be empty.

## Outputs

- `reports_output/monthly_avg_price_by_region.csv`
- `reports_output/high_demand_areas.csv`
- `reports_output/top10_price_changes.csv`
- `reports_output/region_<Region>_monthly_avg.png` (one per region)

## Configuration

- Set a custom database URL via the `DATABASE_URL` environment variable. The script supports SQLAlchemy URLs and will ensure the psycopg2 driver is used.
  - Example:
    - `postgresql+psycopg2://user:pass@host:5432/dbname`

## Common tasks

- Stop/start the database container:
  ```zsh
  docker stop elevate-postgres
  docker start elevate-postgres
  ```

- Reset database (drop and recreate container):
  ```zsh
  docker rm -f elevate-postgres || true
  docker run -d \
    --name elevate-postgres \
    -e POSTGRES_USER=postgres \
    -e POSTGRES_PASSWORD=postgres \
    -e POSTGRES_DB=postgres \
    -p 5433:5432 \
    postgres:16
  ```

## Troubleshooting

- Connection refused at localhost:5433:
  - Ensure Docker Desktop is running and the container is up: `docker ps`
  - Start it if needed: `docker start elevate-postgres`
- Duplicate key errors when seeding:
  - They appear if you re-run the seed script on an already-seeded DB. Either ignore them, or reset the container (see above).
- Matplotlib display issues:
  - The script uses a non-interactive backend by saving PNG files directly; no GUI is required.

## Tech details

- Monthly trends source: `price_trends_monthly` view (from `03_views_and_reports.sql`)
- High demand areas: `high_demand_areas` view
- Top 10 price change: computed as `sale_price - listing_price` for closed transactions

## License

Internal/educational project. Adapt as needed.
