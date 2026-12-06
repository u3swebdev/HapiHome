-- Module A Dynamic Master Lookups (Zero Hardcoding)
INSERT INTO master_lookups (portfolio_id, category, code, label, sort_order) VALUES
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

-- Ensure NULL bed_label uniqueness works cleanly for non-PG flats/shops
CREATE UNIQUE INDEX IF NOT EXISTS uq_rentable_units_non_bed
ON rentable_units (property_id, unit_number)
WHERE bed_label IS NULL AND is_active = TRUE;
