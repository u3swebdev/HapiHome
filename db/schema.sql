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
    CONSTRAINT chk_manager_assignment CHECK (
        (has_manager = FALSE AND manager_user_id IS NULL) OR
        (has_manager = TRUE)
    ),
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
    is_listed_public BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID,
    UNIQUE (property_id, unit_number, bed_label)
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
('11111111-1111-1111-1111-111111111111', 'ASSET_CATEGORY', 'PARKING_EV', 'Parking Bay & EV Sub-Meter Slot', 6)
ON CONFLICT (portfolio_id, category, code) DO NOTHING;

CREATE UNIQUE INDEX IF NOT EXISTS uq_rentable_units_non_bed
ON rentable_units (property_id, unit_number)
WHERE bed_label IS NULL AND is_active = TRUE;