-- Upgrade invoices for Auto Carry-Forward Arrears & Advance Credits
ALTER TABLE invoices
  ADD COLUMN IF NOT EXISTS arrears_brought_forward NUMERIC(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS advance_credit_applied NUMERIC(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS adjustment_notes TEXT;

-- Unapplied Advance Credit Wallet per Tenancy (for overpayments / emergency repair credits)
CREATE TABLE IF NOT EXISTS tenancy_credit_wallet (
    wallet_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    tenancy_id UUID NOT NULL REFERENCES tenancies(tenancy_id) ON DELETE CASCADE,
    available_credit NUMERIC(12,2) NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenancy_id)
);

-- Module F: Maintenance Tickets, Vendor Dispatch & SLA
CREATE TABLE IF NOT EXISTS maintenance_tickets (
    ticket_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    property_id UUID NOT NULL REFERENCES properties(property_id) ON DELETE CASCADE,
    unit_id UUID REFERENCES rentable_units(unit_id) ON DELETE SET NULL,
    tenancy_id UUID REFERENCES tenancies(tenancy_id) ON DELETE SET NULL,
    category_code VARCHAR(40) NOT NULL,
    urgency VARCHAR(20) NOT NULL DEFAULT 'NORMAL',
    description TEXT NOT NULL,
    vendor_name VARCHAR(120),
    vendor_phone VARCHAR(20),
    actual_cost NUMERIC(12,2) NOT NULL DEFAULT 0,
    paid_by_tenant BOOLEAN NOT NULL DEFAULT FALSE,
    credited_to_rent BOOLEAN NOT NULL DEFAULT FALSE,
    owner_approved BOOLEAN NOT NULL DEFAULT TRUE,
    status VARCHAR(30) NOT NULL DEFAULT 'OPEN',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Module G: 24-Hour Entry Notices & Building Broadcasts
CREATE TABLE IF NOT EXISTS property_notices (
    notice_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    property_id UUID NOT NULL REFERENCES properties(property_id) ON DELETE CASCADE,
    unit_id UUID REFERENCES rentable_units(unit_id) ON DELETE SET NULL,
    notice_type_code VARCHAR(40) NOT NULL, -- ENTRY_24H, OUTAGE_ALERT, RENT_REMINDER, GENERAL
    title VARCHAR(160) NOT NULL,
    message_body TEXT NOT NULL,
    scheduled_at TIMESTAMPTZ,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Dynamic Lookups for Modules F & G (Zero Hardcoding)
INSERT INTO master_lookups (portfolio_id, category, code, label, sort_order) VALUES
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'PLUMBING', 'Plumbing & Water Leakage', 1),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'ELECTRICAL', 'Electrical, MCB & Wiring', 2),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'APPLIANCE', 'AC / Geyser / Lift / DG Repair', 3),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'CARPENTRY_LOCK', 'Doors, Locks & Carpentry', 4),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'CLEANING_PEST', 'Deep Cleaning & Pest Control', 5),

('11111111-1111-1111-1111-111111111111', 'NOTICE_TYPE', 'ENTRY_24H', 'Mandatory 24-Hour Inspection / Repair Entry Notice', 1),
('11111111-1111-1111-1111-111111111111', 'NOTICE_TYPE', 'OUTAGE_ALERT', 'Water / Power / Lift Maintenance Broadcast', 2),
('11111111-1111-1111-1111-111111111111', 'NOTICE_TYPE', 'POLICY_UPDATE', 'Society / PG House Rules Notice', 3)
ON CONFLICT (portfolio_id, category, code) DO NOTHING;