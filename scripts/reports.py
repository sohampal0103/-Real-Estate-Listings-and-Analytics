#!/usr/bin/env python3
"""Generate reports from a local PostgreSQL database.

- Connects via SQLAlchemy (psycopg2 driver) using DATABASE_URL env var
- Runs three queries:
  * Monthly average price by region (properties table)
  * Data from `high_demand_areas` view
  * Top 10 properties by price change (property_prices table assumed)
- Saves CSVs and simple matplotlib line charts for each region
- Uses pandas, sqlalchemy, psycopg2
- Includes logging and error handling

Assumptions (if your schema differs, adjust the SQL queries):
- properties(price numeric, region text, listing_date date)
- high_demand_areas is a view
- property_prices(property_id, price_date date, price numeric)

"""

import os
import logging
from pathlib import Path
from typing import Optional

import pandas as pd
import matplotlib.pyplot as plt
from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine


# --- Configuration ---
DEFAULT_DB_URL = "postgresql+psycopg2://postgres:postgres@localhost:5432/postgres"
OUTPUT_DIR = Path(__file__).resolve().parent.parent / "reports_output"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
LOG_FORMAT = "%(asctime)s %(levelname)s %(name)s - %(message)s"

logging.basicConfig(level=logging.INFO, format=LOG_FORMAT)
logger = logging.getLogger("reports")


def get_database_url() -> str:
    db_url = os.getenv("DATABASE_URL")
    if not db_url:
        logger.warning("DATABASE_URL not set; falling back to default local DB URL")
        db_url = DEFAULT_DB_URL
    # If user provided a plain 'postgresql://...' encourage psycopg2 driver by replacing scheme
    if db_url.startswith("postgresql://") and "+psycopg2" not in db_url:
        db_url = db_url.replace("postgresql://", "postgresql+psycopg2://", 1)
    return db_url


def make_engine(db_url: str) -> Engine:
    logger.info("Creating SQLAlchemy engine")
    try:
        engine = create_engine(db_url, pool_pre_ping=True)
        # Quick test connect
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        logger.info("Successfully connected to the database")
        return engine
    except Exception as e:
        logger.exception("Failed to create engine / connect to database: %s", e)
        raise


def fetch_monthly_avg_by_region(engine: Engine) -> Optional[pd.DataFrame]:
    """Fetch monthly average listing price grouped by region by querying the
    `price_trends_monthly` view created in 03_views_and_reports.sql.

    Returns columns: month, region, avg_price
    """
    sql = text(
        """
        SELECT
            month,
            region,
            avg_listing_price AS avg_price
        FROM price_trends_monthly
        WHERE avg_listing_price IS NOT NULL
        ORDER BY region, month
        """
    )
    try:
        logger.info("Running monthly average price by region query")
        df = pd.read_sql(sql, engine)
        logger.info("Fetched %d rows for monthly averages", len(df))
        return df
    except Exception:
        logger.exception("Failed to fetch monthly average by region")
        return None


def fetch_high_demand_areas(engine: Engine) -> Optional[pd.DataFrame]:
    sql = text("SELECT * FROM high_demand_areas")
    try:
        logger.info("Querying high_demand_areas view")
        df = pd.read_sql(sql, engine)
        logger.info("Fetched %d rows from high_demand_areas", len(df))
        return df
    except Exception:
        logger.exception("Failed to fetch high_demand_areas view")
        return None


def fetch_top10_price_changes(engine: Engine) -> Optional[pd.DataFrame]:
    """Compute top 10 properties by price change from listing price to sale price (closed).

    Uses `transactions` (closed) joined to `properties` and orders by absolute change.
    Returns: property_id, price_change, first_price (listing_price), last_price (sale_price)
    """
    sql = text(
        """
        SELECT
            t.property_id,
            (t.sale_price - p.listing_price) AS price_change,
            p.listing_price AS first_price,
            t.sale_price AS last_price
        FROM transactions t
        JOIN properties p ON p.id = t.property_id
        WHERE t.status = 'closed'
        ORDER BY ABS(t.sale_price - p.listing_price) DESC
        LIMIT 10;
        """
    )
    try:
        logger.info("Computing top 10 properties by price change")
        df = pd.read_sql(sql, engine)
        logger.info("Fetched %d rows for top price changes", len(df))
        return df
    except Exception:
        logger.exception("Failed to fetch top 10 price changes")
        return None


def save_csv(df: pd.DataFrame, filename: str) -> Path:
    out = OUTPUT_DIR / filename
    df.to_csv(out, index=False)
    logger.info("Saved CSV: %s", out)
    return out


def plot_monthly_trends(df: pd.DataFrame) -> None:
    """Create line charts of monthly average price per region.

    Expects df to have columns: month (date), region, avg_price
    """
    if df is None or df.empty:
        logger.warning("No data to plot for monthly trends")
        return

    # Ensure correct dtypes
    df = df.copy()
    df["month"] = pd.to_datetime(df["month"]).dt.to_period('M').dt.to_timestamp()

    regions = df["region"].dropna().unique()
    logger.info("Plotting trends for %d regions", len(regions))

    for region in regions:
        rdf = df[df["region"] == region].sort_values("month")
        if rdf.empty:
            continue
        plt.figure(figsize=(10, 5))
        plt.plot(rdf["month"], rdf["avg_price"], marker='o')
        plt.title(f"Monthly Average Price - {region}")
        plt.xlabel("Month")
        plt.ylabel("Average Price")
        plt.grid(True)
        plt.tight_layout()
        safe_region = "".join(c if c.isalnum() or c in (' ', '-', '_') else '_' for c in str(region)).strip()
        out_path = OUTPUT_DIR / f"region_{safe_region}_monthly_avg.png"
        plt.savefig(out_path)
        plt.close()
        logger.info("Saved plot for region %s -> %s", region, out_path)


def main():
    db_url = get_database_url()
    engine = None
    try:
        engine = make_engine(db_url)

        # 1) Monthly avg price by region
        monthly_df = fetch_monthly_avg_by_region(engine)
        if monthly_df is not None and not monthly_df.empty:
            save_csv(monthly_df, "monthly_avg_price_by_region.csv")
            plot_monthly_trends(monthly_df)
        else:
            logger.warning("No monthly average data to save or plot")

        # 2) high_demand_areas view
        hda_df = fetch_high_demand_areas(engine)
        if hda_df is not None:
            save_csv(hda_df, "high_demand_areas.csv")
        else:
            logger.warning("No high_demand_areas data to save")

        # 3) Top 10 properties by price change
        top10_df = fetch_top10_price_changes(engine)
        if top10_df is not None:
            save_csv(top10_df, "top10_price_changes.csv")
        else:
            logger.warning("No top10 price change data to save")

        logger.info("All done. Reports saved to %s", OUTPUT_DIR)

    except Exception as e:
        logger.exception("Unhandled error during report generation: %s", e)
    finally:
        if engine is not None:
            try:
                engine.dispose()
            except Exception:
                logger.debug("Error disposing engine", exc_info=True)


if __name__ == "__main__":
    main()
