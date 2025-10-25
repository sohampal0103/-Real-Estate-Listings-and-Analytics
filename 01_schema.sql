-- PostgreSQL schema for real estate listings and transactions
-- Includes UUID primary keys, constraints, and helpful indexes

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Agents: Listing and buyer agents
CREATE TABLE IF NOT EXISTS agents (
  id UUID PRIMARY KEY,
  first_name TEXT NOT NULL,
  last_name TEXT NOT NULL,
  email TEXT NOT NULL,
  phone TEXT,
  license_number TEXT NOT NULL UNIQUE,
  region TEXT NOT NULL,
  hired_date DATE,
  active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- Case-insensitive uniqueness for emails
CREATE UNIQUE INDEX IF NOT EXISTS ux_agents_email_ci ON agents (LOWER(email));

-- Buyers: Potential or actual buyers
CREATE TABLE IF NOT EXISTS buyers (
  id UUID PRIMARY KEY,
  first_name TEXT NOT NULL,
  last_name TEXT NOT NULL,
  email TEXT NOT NULL,
  phone TEXT,
  preferred_city TEXT,
  preferred_region TEXT,
  budget_min NUMERIC(12,2),
  budget_max NUMERIC(12,2),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- Case-insensitive uniqueness for emails
CREATE UNIQUE INDEX IF NOT EXISTS ux_buyers_email_ci ON buyers (LOWER(email));

-- Properties: Listings inventory
CREATE TABLE IF NOT EXISTS properties (
  id UUID PRIMARY KEY,
  mls_number TEXT UNIQUE,
  address TEXT NOT NULL,
  city TEXT NOT NULL,
  state TEXT NOT NULL,
  zip_code TEXT NOT NULL,
  region TEXT NOT NULL,
  property_type TEXT NOT NULL,
  bedrooms INT,
  bathrooms NUMERIC(3,1),
  square_feet INT,
  lot_size NUMERIC(10,2),
  year_built INT,
  listing_price NUMERIC(12,2) NOT NULL CHECK (listing_price > 0),
  list_date DATE NOT NULL,
  status TEXT NOT NULL,
  listing_agent_id UUID REFERENCES agents(id) ON DELETE SET NULL,
  buyer_agent_id UUID REFERENCES agents(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT chk_property_type
    CHECK (property_type IN ('house','condo','townhouse','apartment','land','multi_family')),
  CONSTRAINT chk_status
    CHECK (status IN ('listed','under_contract','sold','withdrawn')),
  CONSTRAINT chk_bathrooms_nonneg CHECK (bathrooms IS NULL OR bathrooms >= 0),
  CONSTRAINT chk_bedrooms_nonneg CHECK (bedrooms IS NULL OR bedrooms >= 0),
  CONSTRAINT chk_sqft_nonneg CHECK (square_feet IS NULL OR square_feet >= 0),
  CONSTRAINT chk_lot_nonneg CHECK (lot_size IS NULL OR lot_size >= 0),
  CONSTRAINT chk_year_built CHECK (year_built IS NULL OR year_built BETWEEN 1850 AND EXTRACT(YEAR FROM NOW())::INT)
);

-- Helpful indexes for common filters and reports
CREATE INDEX IF NOT EXISTS idx_properties_region ON properties(region);
CREATE INDEX IF NOT EXISTS idx_properties_city ON properties(city);
CREATE INDEX IF NOT EXISTS idx_properties_list_date ON properties(list_date);
CREATE INDEX IF NOT EXISTS idx_properties_active ON properties(region, list_date) WHERE status IN ('listed','under_contract');

-- Transactions: Sales closing records (enforce at most one sale per property)
CREATE TABLE IF NOT EXISTS transactions (
  id UUID PRIMARY KEY,
  property_id UUID NOT NULL REFERENCES properties(id) ON DELETE CASCADE,
  buyer_id UUID NOT NULL REFERENCES buyers(id) ON DELETE RESTRICT,
  listing_agent_id UUID REFERENCES agents(id) ON DELETE SET NULL,
  buyer_agent_id UUID REFERENCES agents(id) ON DELETE SET NULL,
  sale_price NUMERIC(12,2) NOT NULL CHECK (sale_price > 0),
  sale_date DATE NOT NULL,
  closing_costs NUMERIC(12,2) NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'closed',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT chk_tx_status CHECK (status IN ('pending','closed','cancelled')),
  CONSTRAINT ux_transactions_property UNIQUE(property_id)
);

-- Helpful indexes for reporting
CREATE INDEX IF NOT EXISTS idx_transactions_sale_date ON transactions(sale_date);
CREATE INDEX IF NOT EXISTS idx_transactions_property_id ON transactions(property_id);
