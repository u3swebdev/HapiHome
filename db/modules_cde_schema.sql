-- Tenancies & Leases (Module D)
CREATE TABLE IF NOT EXISTS tenancies (
    tenancy_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    unit_id UUID NOT NULL REFERENCES rentable_units(unit_id) ON DELETE RESTRICT,
    lease_type_code VARCHAR(40) NOT NULL,
    tenant_type_code VARCHAR(40) NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    lock_in_months INT NOT NULL DEFAULT 0,
    notice_period_days INT NOT NULL DEFAULT 30,
    rent_free_days INT NOT NULL DEFAULT 0,
    annual_escalation_pct NUMERIC(5,2) NOT NULL DEFAULT 0,
    grace_period_days INT NOT NULL DEFAULT 5,
    late_fee_daily NUMERIC(10,2) NOT NULL DEFAULT 0,
    gst_applicable BOOLEAN NOT NULL DEFAULT FALSE,
    rcm_applicable BOOLEAN NOT NULL DEFAULT FALSE,
    tds_rate_pct NUMERIC(5,2) NOT NULL DEFAULT 0,
    ruid_number VARCHAR(80),
    status VARCHAR(30) NOT NULL DEFAULT 'ACTIVE',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID
);

-- Co-Tenants & DPDP Rules 2025 Masked KYC (Module C)
CREATE TABLE IF NOT EXISTS tenancy_occupants (
    occupant_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    tenancy_id UUID NOT NULL REFERENCES tenancies(tenancy_id) ON DELETE CASCADE,
    tenant_user_id UUID NOT NULL REFERENCES users(user_id) ON DELETE RESTRICT,
    rent_share_pct NUMERIC(5,2) NOT NULL DEFAULT 100.00,
    payer_name VARCHAR(150),
    payer_phone VARCHAR(20),
    kyc_status VARCHAR(30) NOT NULL DEFAULT 'PENDING',
    dpdp_consent_given BOOLEAN NOT NULL DEFAULT FALSE,
    dpdp_consent_timestamp TIMESTAMPTZ,
    police_verification_status VARCHAR(30) NOT NULL DEFAULT 'PENDING',
    scheduled_kyc_purge_date DATE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID
);

-- Utility Meter Readings (In-Memory Photo Verification Reference)
CREATE TABLE IF NOT EXISTS utility_meter_readings (
    reading_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    unit_id UUID NOT NULL REFERENCES rentable_units(unit_id) ON DELETE CASCADE,
    meter_type VARCHAR(30) NOT NULL,
    billing_month DATE NOT NULL,
    previous_reading NUMERIC(12,2) NOT NULL,
    current_reading NUMERIC(12,2) NOT NULL,
    rate_per_unit NUMERIC(10,2) NOT NULL,
    photo_proof_ref TEXT NOT NULL,
    captured_by UUID REFERENCES users(user_id),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID
);

-- Rent, Utility, GST, TDS & HRA Invoices (Module E)
CREATE TABLE IF NOT EXISTS invoices (
    invoice_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    tenancy_id UUID NOT NULL REFERENCES tenancies(tenancy_id) ON DELETE RESTRICT,
    invoice_number VARCHAR(60) NOT NULL,
    billing_period_start DATE NOT NULL,
    billing_period_end DATE NOT NULL,
    due_date DATE NOT NULL,
    base_rent NUMERIC(12,2) NOT NULL DEFAULT 0,
    utility_charges NUMERIC(12,2) NOT NULL DEFAULT 0,
    cam_dg_charges NUMERIC(12,2) NOT NULL DEFAULT 0,
    late_fee NUMERIC(12,2) NOT NULL DEFAULT 0,
    repair_reimbursement_credit NUMERIC(12,2) NOT NULL DEFAULT 0,
    gst_amount NUMERIC(12,2) NOT NULL DEFAULT 0,
    tds_deducted NUMERIC(12,2) NOT NULL DEFAULT 0,
    net_payable NUMERIC(12,2) NOT NULL DEFAULT 0,
    amount_paid NUMERIC(12,2) NOT NULL DEFAULT 0,
    status VARCHAR(30) NOT NULL DEFAULT 'UNPAID',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID,
    UNIQUE (portfolio_id, invoice_number)
);

-- Payments & Manager Cash Verification Queue
CREATE TABLE IF NOT EXISTS payments (
    payment_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    invoice_id UUID NOT NULL REFERENCES invoices(invoice_id) ON DELETE RESTRICT,
    payment_mode_code VARCHAR(30) NOT NULL,
    amount NUMERIC(12,2) NOT NULL,
    utr_or_ref_no VARCHAR(100),
    collected_by_role VARCHAR(30) NOT NULL,
    verification_status VARCHAR(30) NOT NULL DEFAULT 'VERIFIED',
    verified_by UUID REFERENCES users(user_id),
    paid_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID
);

-- Dynamic Master Lookups for Modules C, D & E (Zero Hardcoding)
INSERT INTO master_lookups (portfolio_id, category, code, label, sort_order) VALUES
('11111111-1111-1111-1111-111111111111', 'TENANT_TYPE', 'FAMILY', 'Family (Section 10(13A) HRA)', 1),
('11111111-1111-1111-1111-111111111111', 'TENANT_TYPE', 'BACHELOR_STUDENT', 'Bachelors / Students / Co-Living', 2),
('11111111-1111-1111-1111-111111111111', 'TENANT_TYPE', 'CORPORATE', 'Corporate / Company-Leased Occupant', 3),
('11111111-1111-1111-1111-111111111111', 'TENANT_TYPE', 'COMMERCIAL_B2B', 'Commercial / GST-Registered B2B', 4),

('11111111-1111-1111-1111-111111111111', 'LEASE_TYPE', '11_MONTH_LL', '11-Month Leave & License Agreement', 1),
('11111111-1111-1111-1111-111111111111', 'LEASE_TYPE', 'REGISTERED_12M', 'Registered >12-Month Residential Lease', 2),
('11111111-1111-1111-1111-111111111111', 'LEASE_TYPE', 'PG_MONTHLY', 'PG / Co-Living Monthly Bed Contract', 3),
('11111111-1111-1111-1111-111111111111', 'LEASE_TYPE', 'COMMERCIAL_FITOUT', 'Commercial Fit-Out & CAM Lease', 4),

('11111111-1111-1111-1111-111111111111', 'METER_TYPE', 'ELECTRICITY', 'State DISCOM / Sub-Meter Electricity', 1),
('11111111-1111-1111-1111-111111111111', 'METER_TYPE', 'WATER', 'Piped Water Sub-Meter', 2),
('11111111-1111-1111-1111-111111111111', 'METER_TYPE', 'GAS', 'Piped PNG Gas Meter', 3),
('11111111-1111-1111-1111-111111111111', 'METER_TYPE', 'DG_BACKUP', 'Commercial Diesel Generator (DG) Units', 4),
('11111111-1111-1111-1111-111111111111', 'METER_TYPE', 'EV_CHARGER', 'Dedicated EV Charger Sub-Meter', 5),

('11111111-1111-1111-1111-111111111111', 'PAYMENT_MODE', 'UPI', 'Direct 0%-Fee UPI / QR Link', 1),
('11111111-1111-1111-1111-111111111111', 'PAYMENT_MODE', 'NEFT_UTR', 'NEFT / IMPS / RTGS (UTR Ref)', 2),
('11111111-1111-1111-1111-111111111111', 'PAYMENT_MODE', 'CASH', 'Cash Collection (Manager Needs Owner Ack)', 3),
('11111111-1111-1111-1111-111111111111', 'PAYMENT_MODE', 'CHEQUE', 'Bank Cheque / DD', 4)
ON CONFLICT (portfolio_id, category, code) DO NOTHING;