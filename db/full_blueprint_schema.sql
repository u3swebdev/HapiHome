CREATE EXTENSION IF NOT EXISTS "pgcrypto";

CREATE TABLE IF NOT EXISTS saas_portfolios (
    portfolio_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_name VARCHAR(150) NOT NULL,
    primary_contact_phone VARCHAR(20) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID
);

CREATE TABLE IF NOT EXISTS master_lookups (
    lookup_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID REFERENCES saas_portfolios(portfolio_id) ON DELETE CASCADE,
    category VARCHAR(60) NOT NULL,
    code VARCHAR(60) NOT NULL,
    label VARCHAR(120) NOT NULL,
    meta_json JSONB DEFAULT '{}'::jsonb,
    sort_order INT NOT NULL DEFAULT 0,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID,
    UNIQUE (portfolio_id, category, code)
);

CREATE TABLE IF NOT EXISTS users (
    user_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    full_name VARCHAR(150) NOT NULL,
    email VARCHAR(150),
    phone VARCHAR(20) NOT NULL,
    role_code VARCHAR(40) NOT NULL,
    owner_type_code VARCHAR(40),
    pan_encrypted TEXT,
    pan_masked VARCHAR(16),
    aadhaar_masked VARCHAR(16),
    is_nri BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID,
    UNIQUE (portfolio_id, phone, role_code)
);

CREATE TABLE IF NOT EXISTS properties (
    property_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    property_code VARCHAR(40) NOT NULL,
    property_name VARCHAR(180) NOT NULL,
    property_type_code VARCHAR(40) NOT NULL,
    address_line1 TEXT NOT NULL,
    city VARCHAR(80) NOT NULL,
    state VARCHAR(80) NOT NULL,
    pincode VARCHAR(12) NOT NULL,
    carpet_area_sqft NUMERIC(12,2),
    super_builtup_sqft NUMERIC(12,2),
    sanctioned_load_kva NUMERIC(10,2),
    fire_noc_expiry DATE,
    has_manager BOOLEAN NOT NULL DEFAULT FALSE,
    manager_user_id UUID REFERENCES users(user_id) ON DELETE SET NULL,
    manager_permissions JSONB DEFAULT '{"can_log_cash": false, "can_verify_kyc": true, "can_assign_vendors": true}'::jsonb,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID,
    UNIQUE (portfolio_id, property_code)
);

CREATE TABLE IF NOT EXISTS property_co_owners (
    co_owner_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    property_id UUID NOT NULL REFERENCES properties(property_id) ON DELETE CASCADE,
    owner_user_id UUID NOT NULL REFERENCES users(user_id) ON DELETE RESTRICT,
    ownership_pct NUMERIC(5,2) NOT NULL CHECK (ownership_pct > 0 AND ownership_pct <= 100),
    upi_vpa VARCHAR(100),
    bank_account_masked VARCHAR(30),
    ifsc_code VARCHAR(20),
    is_primary BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID,
    UNIQUE (property_id, owner_user_id)
);

CREATE TABLE IF NOT EXISTS rentable_units (
    unit_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    property_id UUID NOT NULL REFERENCES properties(property_id) ON DELETE CASCADE,
    floor_label VARCHAR(40) NOT NULL,
    unit_number VARCHAR(60) NOT NULL,
    bed_label VARCHAR(40),
    unit_type_code VARCHAR(40) NOT NULL,
    monthly_base_rent NUMERIC(12,2) NOT NULL DEFAULT 0,
    security_deposit_amount NUMERIC(12,2) NOT NULL DEFAULT 0,
    maintenance_cam_amount NUMERIC(12,2) NOT NULL DEFAULT 0,
    occupancy_status VARCHAR(30) NOT NULL DEFAULT 'VACANT',
    is_listed_public BOOLEAN NOT NULL DEFAULT TRUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID
);

CREATE TABLE IF NOT EXISTS unit_assets_keys (
    asset_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    unit_id UUID NOT NULL REFERENCES rentable_units(unit_id) ON DELETE CASCADE,
    asset_category VARCHAR(40) NOT NULL,
    item_name VARCHAR(120) NOT NULL,
    serial_or_bay_no VARCHAR(80),
    quantity INT NOT NULL DEFAULT 1,
    condition_notes TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID
);

-- Module B: Prospect Leads & Showing Scheduler
CREATE TABLE IF NOT EXISTS leads_showings (
    lead_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    property_id UUID NOT NULL REFERENCES properties(property_id) ON DELETE CASCADE,
    unit_id UUID REFERENCES rentable_units(unit_id) ON DELETE SET NULL,
    prospect_name VARCHAR(140) NOT NULL,
    prospect_phone VARCHAR(20) NOT NULL,
    tenant_profile VARCHAR(40) NOT NULL DEFAULT 'FAMILY',
    budget_max NUMERIC(12,2) DEFAULT 0,
    food_pref VARCHAR(30) DEFAULT 'ANY',
    showing_slot TIMESTAMPTZ,
    lead_status VARCHAR(30) NOT NULL DEFAULT 'NEW',
    notes TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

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
    annual_escalation_pct NUMERIC(5,2) NOT NULL DEFAULT 5.00,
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

CREATE TABLE IF NOT EXISTS tenancy_credit_wallet (
    wallet_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    tenancy_id UUID NOT NULL REFERENCES tenancies(tenancy_id) ON DELETE CASCADE,
    available_credit NUMERIC(12,2) NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenancy_id)
);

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
    arrears_brought_forward NUMERIC(12,2) NOT NULL DEFAULT 0,
    advance_credit_applied NUMERIC(12,2) NOT NULL DEFAULT 0,
    adjustment_notes TEXT,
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

ALTER TABLE invoices ADD COLUMN IF NOT EXISTS arrears_brought_forward NUMERIC(12,2) NOT NULL DEFAULT 0;
ALTER TABLE invoices ADD COLUMN IF NOT EXISTS advance_credit_applied NUMERIC(12,2) NOT NULL DEFAULT 0;
ALTER TABLE invoices ADD COLUMN IF NOT EXISTS adjustment_notes TEXT;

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

ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS tenancy_id UUID;
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS vendor_name VARCHAR(120);
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS vendor_phone VARCHAR(20);
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS actual_cost NUMERIC(12,2) NOT NULL DEFAULT 0;
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS paid_by_tenant BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS credited_to_rent BOOLEAN NOT NULL DEFAULT FALSE;

CREATE TABLE IF NOT EXISTS property_notices (
    notice_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    property_id UUID NOT NULL REFERENCES properties(property_id) ON DELETE CASCADE,
    unit_id UUID REFERENCES rentable_units(unit_id) ON DELETE SET NULL,
    notice_type_code VARCHAR(40) NOT NULL,
    title VARCHAR(160) NOT NULL,
    message_body TEXT NOT NULL,
    scheduled_at TIMESTAMPTZ,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Module G: Visitor, Overnight PG Guest & Domestic Help Gate Passes
CREATE TABLE IF NOT EXISTS visitor_gate_logs (
    gate_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL REFERENCES saas_portfolios(portfolio_id) ON DELETE RESTRICT,
    property_id UUID NOT NULL REFERENCES properties(property_id) ON DELETE CASCADE,
    unit_id UUID REFERENCES rentable_units(unit_id) ON DELETE SET NULL,
    pass_type VARCHAR(40) NOT NULL, -- OVERNIGHT_GUEST, DOMESTIC_HELP, PET_PASS, DELIVERY_VENDOR
    visitor_name VARCHAR(140) NOT NULL,
    visitor_phone VARCHAR(20),
    valid_until TIMESTAMPTZ,
    approval_status VARCHAR(30) NOT NULL DEFAULT 'APPROVED',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS audit_logs (
    audit_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    portfolio_id UUID NOT NULL,
    actor_user_id UUID,
    entity_name VARCHAR(80) NOT NULL,
    entity_id UUID NOT NULL,
    action_type VARCHAR(40) NOT NULL,
    old_values JSONB,
    new_values JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO saas_portfolios (portfolio_id, portfolio_name, primary_contact_phone)
VALUES ('11111111-1111-1111-1111-111111111111', 'U3S Demo Portfolio', '7992616555')
ON CONFLICT DO NOTHING;

INSERT INTO master_lookups (portfolio_id, category, code, label, sort_order) VALUES
('11111111-1111-1111-1111-111111111111', 'PROPERTY_TYPE', 'FLAT', 'Apartment / Residential Flat', 1),
('11111111-1111-1111-1111-111111111111', 'PROPERTY_TYPE', 'HOUSE', 'Independent House / Villa', 2),
('11111111-1111-1111-1111-111111111111', 'PROPERTY_TYPE', 'PG_HOSTEL', 'PG / Hostel / Co-Living (Bed-Level)', 3),
('11111111-1111-1111-1111-111111111111', 'PROPERTY_TYPE', 'COMMERCIAL', 'Commercial Office / Retail / Godown', 4),
('11111111-1111-1111-1111-111111111111', 'PROPERTY_TYPE', 'LAND_PARKING', 'Open Land / Parking Bay / Leased Machinery', 5),
('11111111-1111-1111-1111-111111111111', 'OWNER_TYPE', 'SOLO', 'Solo DIY Landlord', 1),
('11111111-1111-1111-1111-111111111111', 'OWNER_TYPE', 'PORTFOLIO', 'Multi-Property Portfolio Investor', 2),
('11111111-1111-1111-1111-111111111111', 'OWNER_TYPE', 'HUF', 'Co-Owners / Joint Family / HUF', 3),
('11111111-1111-1111-1111-111111111111', 'OWNER_TYPE', 'NRI', 'NRI / Remote Owner (31.2% TDS)', 4),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', '1BHK', '1 BHK Residential Flat', 1),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', '2BHK', '2 BHK Residential Flat', 2),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', '3BHK', '3 BHK Residential Flat', 3),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', 'SINGLE_BED', 'PG / Co-Living Single Occupancy Bed', 4),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', 'TWIN_BED', 'PG / Co-Living Twin Sharing Bed', 5),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', 'TRIPLE_BED', 'PG / Co-Living Triple Sharing Bed', 6),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', 'QUAD_BED', 'PG / Co-Living 4-Sharing Bed', 7),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', 'OFFICE_SPACE', 'Commercial Office Suite', 8),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', 'RETAIL_SHOP', 'Commercial Retail Shop / Showroom', 9),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', 'GODOWN', 'Warehouse / Godown', 10),
('11111111-1111-1111-1111-111111111111', 'UNIT_TYPE', 'PARKING_BAY', 'Dedicated 2W/4W Parking / EV Bay', 11),
('11111111-1111-1111-1111-111111111111', 'ASSET_CATEGORY', 'KEY', 'Door / Mailbox / Padlock Keys', 1),
('11111111-1111-1111-1111-111111111111', 'ASSET_CATEGORY', 'REMOTE', 'Gate / Garage / AC Remote', 2),
('11111111-1111-1111-1111-111111111111', 'ASSET_CATEGORY', 'RFID', 'RFID Access Card / Biometric Tag', 3),
('11111111-1111-1111-1111-111111111111', 'ASSET_CATEGORY', 'APPLIANCE', 'AC / Geyser / Fan / Appliance (Serial)', 4),
('11111111-1111-1111-1111-111111111111', 'ASSET_CATEGORY', 'FURNITURE', 'Bed / Wardrobe / Desk / Chair', 5),
('11111111-1111-1111-1111-111111111111', 'ASSET_CATEGORY', 'PARKING_EV', 'Parking Bay & EV Sub-Meter Slot', 6),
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
('11111111-1111-1111-1111-111111111111', 'PAYMENT_MODE', 'CHEQUE', 'Bank Cheque / DD', 4),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'PLUMBING', 'Plumbing & Water Leakage', 1),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'ELECTRICAL', 'Electrical, MCB & Wiring', 2),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'APPLIANCE', 'AC / Geyser / Lift / DG Repair', 3),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'CARPENTRY_LOCK', 'Doors, Locks & Carpentry', 4),
('11111111-1111-1111-1111-111111111111', 'TICKET_CATEGORY', 'CLEANING_PEST', 'Deep Cleaning & Pest Control', 5),
('11111111-1111-1111-1111-111111111111', 'NOTICE_TYPE', 'ENTRY_24H', 'Mandatory 24-Hour Inspection / Repair Entry Notice', 1),
('11111111-1111-1111-1111-111111111111', 'NOTICE_TYPE', 'OUTAGE_ALERT', 'Water / Power / Lift Maintenance Broadcast', 2),
('11111111-1111-1111-1111-111111111111', 'NOTICE_TYPE', 'POLICY_UPDATE', 'Society / PG House Rules Notice', 3),
('11111111-1111-1111-1111-111111111111', 'GATE_PASS_TYPE', 'OVERNIGHT_GUEST', 'Overnight PG / Flat Guest Approval', 1),
('11111111-1111-1111-1111-111111111111', 'GATE_PASS_TYPE', 'DOMESTIC_HELP', 'Maid / Cook / Driver Gate Pass', 2),
('11111111-1111-1111-1111-111111111111', 'GATE_PASS_TYPE', 'PET_PASS', 'Registered Pet Approval Pass', 3)
ON CONFLICT (portfolio_id, category, code) DO NOTHING;