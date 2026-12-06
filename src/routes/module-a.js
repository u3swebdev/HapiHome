const express = require('express');

module.exports = function createModuleARouter(pool, portfolioId) {
  const router = express.Router();

  router.get('/overview', async (req, res) => {
    try {
      const { property_id } = req.query;
      const params = property_id ? [portfolioId, property_id] : [portfolioId];
      const propFilter = property_id ? 'AND u.property_id = $2' : '';
      const coFilter = property_id ? 'AND c.property_id = $2' : '';

      const [unitsRes, assetsRes, coOwnersRes] = await Promise.all([
        pool.query(
          `SELECT u.*, p.property_name, p.property_code, ml.label AS unit_type_label
           FROM rentable_units u
           JOIN properties p ON u.property_id = p.property_id
           LEFT JOIN master_lookups ml ON ml.category = 'UNIT_TYPE'
             AND ml.code = u.unit_type_code AND ml.portfolio_id = u.portfolio_id
           WHERE u.portfolio_id = $1 AND u.is_active = TRUE AND u.deleted_at IS NULL
             AND p.is_active = TRUE ${propFilter}
           ORDER BY p.property_name ASC, u.floor_label ASC, u.unit_number ASC, u.bed_label ASC NULLS FIRST`,
          params
        ),
        pool.query(
          `SELECT a.*, u.unit_number, u.bed_label, p.property_name, ml.label AS asset_category_label
           FROM unit_assets_keys a
           JOIN rentable_units u ON a.unit_id = u.unit_id
           JOIN properties p ON u.property_id = p.property_id
           LEFT JOIN master_lookups ml ON ml.category = 'ASSET_CATEGORY'
             AND ml.code = a.asset_category AND ml.portfolio_id = a.portfolio_id
           WHERE a.portfolio_id = $1 AND a.is_active = TRUE AND a.deleted_at IS NULL
             AND u.is_active = TRUE ${propFilter}
           ORDER BY p.property_name ASC, u.unit_number ASC, a.created_at DESC`,
          params
        ),
        pool.query(
          `SELECT c.*, usr.full_name AS owner_name, usr.phone AS owner_phone,
                  usr.pan_masked, usr.owner_type_code, usr.is_nri,
                  p.property_name, p.property_code
           FROM property_co_owners c
           JOIN users usr ON c.owner_user_id = usr.user_id
           JOIN properties p ON c.property_id = p.property_id
           WHERE c.portfolio_id = $1 AND c.is_active = TRUE AND c.deleted_at IS NULL
             AND p.is_active = TRUE ${coFilter}
           ORDER BY p.property_name ASC, c.is_primary DESC, c.ownership_pct DESC`,
          params
        )
      ]);

      res.json({
        success: true,
        units: unitsRes.rows,
        assets: assetsRes.rows,
        co_owners: coOwnersRes.rows
      });
    } catch (err) {
      res.status(500).json({ success: false, message: err.message });
    }
  });

  router.post('/units/bulk', async (req, res) => {
    const client = await pool.connect();
    try {
      const {
        property_id,
        floor_label,
        unit_prefix,
        start_number,
        count,
        beds_per_unit,
        unit_type_code,
        monthly_base_rent,
        security_deposit_amount,
        maintenance_cam_amount,
        is_listed_public
      } = req.body;

      if (!property_id || !floor_label || !unit_prefix || !unit_type_code) {
        throw new Error('Property, floor label, unit prefix, and unit type are required.');
      }

      const unitCount = Math.max(1, Math.min(100, parseInt(count || '1', 10)));
      const startNum = parseInt(start_number || '1', 10);
      const bedCount = Math.max(0, Math.min(8, parseInt(beds_per_unit || '0', 10)));
      const bedLabels = ['Bed A', 'Bed B', 'Bed C', 'Bed D', 'Bed E', 'Bed F', 'Bed G', 'Bed H'];

      await client.query('BEGIN');
      const createdUnits = [];

      for (let i = 0; i < unitCount; i++) {
        const numStr = String(startNum + i).padStart(2, '0');
        const unitNumber = `${unit_prefix.trim()}${numStr}`;

        if (bedCount > 0) {
          for (let b = 0; b < bedCount; b++) {
            const ins = await client.query(
              `INSERT INTO rentable_units (
                portfolio_id, property_id, floor_label, unit_number, bed_label,
                unit_type_code, monthly_base_rent, security_deposit_amount,
                maintenance_cam_amount, is_listed_public
              ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
              RETURNING *`,
              [
                portfolioId, property_id, floor_label.trim(), unitNumber, bedLabels[b],
                unit_type_code, Number(monthly_base_rent || 0), Number(security_deposit_amount || 0),
                Number(maintenance_cam_amount || 0), Boolean(is_listed_public)
              ]
            );
            createdUnits.push(ins.rows[0]);
          }
        } else {
          const ins = await client.query(
            `INSERT INTO rentable_units (
              portfolio_id, property_id, floor_label, unit_number, bed_label,
              unit_type_code, monthly_base_rent, security_deposit_amount,
              maintenance_cam_amount, is_listed_public
            ) VALUES ($1,$2,$3,$4,NULL,$5,$6,$7,$8,$9)
            RETURNING *`,
            [
              portfolioId, property_id, floor_label.trim(), unitNumber,
              unit_type_code, Number(monthly_base_rent || 0), Number(security_deposit_amount || 0),
              Number(maintenance_cam_amount || 0), Boolean(is_listed_public)
            ]
          );
          createdUnits.push(ins.rows[0]);
        }
      }

      await client.query('COMMIT');
      res.status(201).json({ success: true, count: createdUnits.length, data: createdUnits });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  router.delete('/units/:unitId', async (req, res) => {
    try {
      await pool.query(
        `UPDATE rentable_units SET is_active = FALSE, deleted_at = NOW(), updated_at = NOW()
         WHERE unit_id = $1 AND portfolio_id = $2`,
        [req.params.unitId, portfolioId]
      );
      res.json({ success: true });
    } catch (err) {
      res.status(500).json({ success: false, message: err.message });
    }
  });

  // Bulk Multi-Item Asset / Key / Fixture Endpoint (+ Add More Support)
  router.post('/assets/bulk', async (req, res) => {
    const client = await pool.connect();
    try {
      const { unit_id, items } = req.body;
      if (!unit_id || !Array.isArray(items) || items.length === 0) {
        throw new Error('Select a unit/bed and add at least one handover item.');
      }

      await client.query('BEGIN');
      const saved = [];

      for (let i = 0; i < items.length; i++) {
        const it = items[i];
        if (!it.asset_category || !it.item_name) {
          throw new Error(`Item #${i + 1} requires both Category and Description.`);
        }
        const ins = await client.query(
          `INSERT INTO unit_assets_keys (
            portfolio_id, unit_id, asset_category, item_name,
            serial_or_bay_no, quantity, condition_notes
          ) VALUES ($1,$2,$3,$4,$5,$6,$7)
          RETURNING *`,
          [
            portfolioId,
            unit_id,
            it.asset_category,
            it.item_name.trim(),
            it.serial_or_bay_no ? it.serial_or_bay_no.trim() : null,
            Math.max(1, parseInt(it.quantity || '1', 10)),
            it.condition_notes ? it.condition_notes.trim() : null
          ]
        );
        saved.push(ins.rows[0]);
      }

      await client.query(
        `INSERT INTO audit_logs (portfolio_id, entity_name, entity_id, action_type, new_values)
         VALUES ($1, 'unit_assets_keys', $2, 'BULK_CREATE', $3)`,
        [portfolioId, unit_id, JSON.stringify({ count: saved.length })]
      );

      await client.query('COMMIT');
      res.status(201).json({ success: true, count: saved.length, data: saved });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  router.delete('/assets/:assetId', async (req, res) => {
    try {
      await pool.query(
        `UPDATE unit_assets_keys SET is_active = FALSE, deleted_at = NOW(), updated_at = NOW()
         WHERE asset_id = $1 AND portfolio_id = $2`,
        [req.params.assetId, portfolioId]
      );
      res.json({ success: true });
    } catch (err) {
      res.status(500).json({ success: false, message: err.message });
    }
  });

  router.post('/co-owners/save-splits', async (req, res) => {
    const client = await pool.connect();
    try {
      const { property_id, splits } = req.body;
      if (!property_id || !Array.isArray(splits) || splits.length === 0) {
        throw new Error('Property and at least one co-owner split row are required.');
      }

      const totalPct = splits.reduce((sum, s) => sum + Number(s.ownership_pct || 0), 0);
      if (Math.abs(totalPct - 100) > 0.01) {
        throw new Error(`Ownership percentages must equal 100.00% (Current: ${totalPct.toFixed(2)}%).`);
      }

      await client.query('BEGIN');

      await client.query(
        `UPDATE property_co_owners SET is_active = FALSE, deleted_at = NOW(), updated_at = NOW()
         WHERE property_id = $1 AND portfolio_id = $2 AND is_active = TRUE`,
        [property_id, portfolioId]
      );

      for (let i = 0; i < splits.length; i++) {
        const row = splits[i];
        if (!row.full_name || !row.phone) {
          throw new Error(`Co-owner row #${i + 1} requires full name and phone.`);
        }

        const panClean = (row.pan || '').trim().toUpperCase();
        const panMasked = panClean.length === 10
          ? `${panClean.slice(0, 2)}XXXXX${panClean.slice(7)}`
          : (panClean || null);

        const acctClean = (row.bank_account || '').trim();
        const acctMasked = acctClean.length > 4 ? `XXXX${acctClean.slice(-4)}` : (acctClean || null);
        const isNri = row.owner_type_code === 'NRI';

        const userUpsert = await client.query(
          `INSERT INTO users (
            portfolio_id, full_name, phone, role_code, owner_type_code, pan_masked, is_nri
          ) VALUES ($1,$2,$3,'LANDLORD',$4,$5,$6)
          ON CONFLICT (portfolio_id, phone, role_code)
          DO UPDATE SET
            full_name = EXCLUDED.full_name,
            owner_type_code = EXCLUDED.owner_type_code,
            pan_masked = COALESCE(EXCLUDED.pan_masked, users.pan_masked),
            is_nri = EXCLUDED.is_nri,
            is_active = TRUE,
            deleted_at = NULL,
            updated_at = NOW()
          RETURNING user_id`,
          [portfolioId, row.full_name.trim(), row.phone.trim(), row.owner_type_code || 'SOLO', panMasked, isNri]
        );

        const ownerUserId = userUpsert.rows[0].user_id;

        await client.query(
          `DELETE FROM property_co_owners WHERE property_id = $1 AND owner_user_id = $2 AND is_active = FALSE`,
          [property_id, ownerUserId]
        );

        await client.query(
          `INSERT INTO property_co_owners (
            portfolio_id, property_id, owner_user_id, ownership_pct,
            upi_vpa, bank_account_masked, ifsc_code, is_primary
          ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
          [
            portfolioId, property_id, ownerUserId, Number(row.ownership_pct),
            row.upi_vpa ? row.upi_vpa.trim() : null,
            acctMasked,
            row.ifsc_code ? row.ifsc_code.trim().toUpperCase() : null,
            i === 0
          ]
        );
      }

      await client.query('COMMIT');
      res.status(201).json({ success: true });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  return router;
};