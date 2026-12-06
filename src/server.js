require('dotenv').config();
const express = require('express');
const helmet = require('helmet');
const cors = require('cors');
const fs = require('fs');
const path = require('path');
const { Pool } = require('pg');
const createModuleARouter = require('./routes/module-a');
const createModulesCDERouter = require('./routes/modules-cde');
const createModulesFGHIRouter = require('./routes/modules-fghi');

const app = express();
const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: { rejectUnauthorized: false }
});

app.use(helmet({ contentSecurityPolicy: false }));
app.use(cors());
app.use(express.json());
app.use(express.static(path.join(__dirname, '..', 'public')));

const PORTFOLIO_ID = process.env.DEFAULT_PORTFOLIO_ID || '11111111-1111-1111-1111-111111111111';

let schemaSynced = false;
async function ensureSchemaOnce() {
  if (schemaSynced || !process.env.DATABASE_URL) return;
  const schemaPath = path.join(__dirname, '..', 'db', 'full_blueprint_schema.sql');
  if (fs.existsSync(schemaPath)) {
    const sql = fs.readFileSync(schemaPath, 'utf8').replace(/^\uFEFF/, '');
    await pool.query(sql);
    schemaSynced = true;
  }
}

app.use(async (req, res, next) => {
  try {
    await ensureSchemaOnce();
    next();
  } catch (err) {
    res.status(500).json({ success: false, message: 'DB Schema Sync Error: ' + err.message });
  }
});

app.use('/api/module-a', createModuleARouter(pool, PORTFOLIO_ID));
app.use('/api/modules-cde', createModulesCDERouter(pool, PORTFOLIO_ID));
app.use('/api/modules-fghi', createModulesFGHIRouter(pool, PORTFOLIO_ID));

app.get('/api/bootstrap', async (req, res) => {
  try {
    const [lookupsRes, managersRes, propertiesRes, statsRes] = await Promise.all([
      pool.query(
        `SELECT category, code, label FROM master_lookups
         WHERE portfolio_id = $1 AND is_active = TRUE AND deleted_at IS NULL
         ORDER BY category, sort_order ASC`,
        [PORTFOLIO_ID]
      ),
      pool.query(
        `SELECT user_id, full_name, phone, email FROM users
         WHERE portfolio_id = $1 AND role_code = 'MANAGER' AND is_active = TRUE AND deleted_at IS NULL
         ORDER BY full_name ASC`,
        [PORTFOLIO_ID]
      ),
      pool.query(
        `SELECT p.*, u.full_name AS manager_name, u.phone AS manager_phone,
                ml.label AS property_type_label
         FROM properties p
         LEFT JOIN users u ON p.manager_user_id = u.user_id
         LEFT JOIN master_lookups ml ON ml.category = 'PROPERTY_TYPE'
           AND ml.code = p.property_type_code AND ml.portfolio_id = p.portfolio_id
         WHERE p.portfolio_id = $1 AND p.is_active = TRUE AND p.deleted_at IS NULL
         ORDER BY p.created_at DESC`,
        [PORTFOLIO_ID]
      ),
      pool.query(
        `SELECT
           (SELECT COUNT(*) FROM properties WHERE portfolio_id = $1 AND is_active = TRUE AND deleted_at IS NULL) AS total_properties,
           (SELECT COUNT(*) FROM rentable_units WHERE portfolio_id = $1 AND is_active = TRUE AND deleted_at IS NULL) AS total_units,
           (SELECT COUNT(*) FROM rentable_units WHERE portfolio_id = $1 AND occupancy_status = 'VACANT' AND is_active = TRUE AND deleted_at IS NULL) AS vacant_units,
           (SELECT COUNT(*) FROM tenancies WHERE portfolio_id = $1 AND status = 'ACTIVE' AND is_active = TRUE AND deleted_at IS NULL) AS active_tenancies,
           (SELECT COALESCE(SUM(GREATEST(0, net_payable - amount_paid)), 0) FROM invoices WHERE portfolio_id = $1 AND status IN ('UNPAID','PARTIAL','OVERDUE') AND is_active = TRUE) AS pending_dues`,
        [PORTFOLIO_ID]
      )
    ]);

    res.json({
      success: true,
      lookups: lookupsRes.rows,
      managers: managersRes.rows,
      properties: propertiesRes.rows,
      stats: statsRes.rows[0]
    });
  } catch (err) {
    res.status(500).json({ success: false, message: err.message });
  }
});

app.post('/api/properties', async (req, res) => {
  const client = await pool.connect();
  try {
    const {
      property_code, property_name, property_type_code, address_line1,
      city, state, pincode, carpet_area_sqft, sanctioned_load_kva,
      has_manager, manager_mode, manager_user_id, new_manager_name, new_manager_phone,
      manager_permissions
    } = req.body;

    await client.query('BEGIN');
    let resolvedManagerId = null;

    if (Boolean(has_manager)) {
      if (manager_mode === 'NEW') {
        if (!new_manager_name || !new_manager_phone) {
          throw new Error('Manager name and phone are required when onboarding a new manager.');
        }
        const newMgr = await client.query(
          `INSERT INTO users (portfolio_id, full_name, phone, role_code)
           VALUES ($1, $2, $3, 'MANAGER')
           ON CONFLICT (portfolio_id, phone, role_code)
           DO UPDATE SET full_name = EXCLUDED.full_name, is_active = TRUE, deleted_at = NULL
           RETURNING user_id`,
          [PORTFOLIO_ID, new_manager_name.trim(), new_manager_phone.trim()]
        );
        resolvedManagerId = newMgr.rows[0].user_id;
      } else {
        if (!manager_user_id) {
          throw new Error('Select an existing manager or uncheck "Assign a Property Manager".');
        }
        resolvedManagerId = manager_user_id;
      }
    }

    const propResult = await client.query(
      `INSERT INTO properties (
        portfolio_id, property_code, property_name, property_type_code,
        address_line1, city, state, pincode, carpet_area_sqft, sanctioned_load_kva,
        has_manager, manager_user_id, manager_permissions
      ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)
      RETURNING *`,
      [
        PORTFOLIO_ID, property_code.trim(), property_name.trim(), property_type_code,
        address_line1.trim(), city.trim(), state.trim(), pincode.trim(),
        carpet_area_sqft || null, sanctioned_load_kva || null,
        Boolean(has_manager), resolvedManagerId,
        JSON.stringify(manager_permissions || { can_log_cash: false, can_verify_kyc: true, can_assign_vendors: true })
      ]
    );

    await client.query('COMMIT');
    res.status(201).json({ success: true, data: propResult.rows[0] });
  } catch (err) {
    await client.query('ROLLBACK');
    res.status(400).json({ success: false, message: err.message });
  } finally {
    client.release();
  }
});

app.delete('/api/properties/:id', async (req, res) => {
  try {
    await pool.query(
      `UPDATE properties SET is_active = FALSE, deleted_at = NOW(), updated_at = NOW()
       WHERE property_id = $1 AND portfolio_id = $2`,
      [req.params.id, PORTFOLIO_ID]
    );
    res.json({ success: true });
  } catch (err) {
    res.status(500).json({ success: false, message: err.message });
  }
});

if (!process.env.VERCEL) {
  const PORT = process.env.PORT || 4020;
  ensureSchemaOnce()
    .then(() => {
      app.listen(PORT, () => console.log(`HapiTanent running on http://localhost:${PORT}`));
    })
    .catch((err) => {
      console.error('Startup DB Sync Error:', err.message);
      process.exit(1);
    });
}

module.exports = app;