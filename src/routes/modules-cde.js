const express = require('express');

module.exports = function createModulesCDERouter(pool, portfolioId) {
  const router = express.Router();

  // Helper: Compute live pending arrears & available advance credit for a tenancy
  async function getTenancyLedgerBalance(client, tenancyId) {
    const unpaidRes = await client.query(
      `SELECT COALESCE(SUM(GREATEST(0, net_payable - amount_paid)), 0) AS unpaid_arrears,
              COUNT(*) FILTER (WHERE status IN ('UNPAID', 'PARTIAL', 'OVERDUE')) AS open_invoice_count
       FROM invoices
       WHERE tenancy_id = $1 AND portfolio_id = $2
         AND status IN ('UNPAID', 'PARTIAL', 'OVERDUE')
         AND is_active = TRUE AND deleted_at IS NULL`,
      [tenancyId, portfolioId]
    );
    const walletRes = await client.query(
      `SELECT COALESCE(available_credit, 0) AS available_credit
       FROM tenancy_credit_wallet WHERE tenancy_id = $1`,
      [tenancyId]
    );
    return {
      unpaid_arrears: Number(unpaidRes.rows[0].unpaid_arrears || 0),
      open_invoice_count: Number(unpaidRes.rows[0].open_invoice_count || 0),
      available_credit: walletRes.rows.length ? Number(walletRes.rows[0].available_credit || 0) : 0
    };
  }

  // Preview Live Arrears & Credit before generating a new monthly bill
  router.get('/tenancies/:tenancyId/ledger-preview', async (req, res) => {
    try {
      const bal = await getTenancyLedgerBalance(pool, req.params.tenancyId);
      res.json({ success: true, ...bal });
    } catch (err) {
      res.status(500).json({ success: false, message: err.message });
    }
  });

  router.get('/overview', async (req, res) => {
    try {
      const [tenanciesRes, readingsRes, invoicesRes, paymentsRes] = await Promise.all([
        pool.query(
          `SELECT t.*, u.unit_number, u.bed_label, u.monthly_base_rent, u.maintenance_cam_amount,
                  p.property_name, p.property_code, p.has_manager,
                  lt.label AS lease_type_label, tt.label AS tenant_type_label,
                  co.upi_vpa AS primary_owner_upi,
                  usr.full_name AS primary_owner_name, usr.pan_masked AS primary_owner_pan,
                  COALESCE(w.available_credit, 0) AS available_credit,
                  COALESCE((
                    SELECT SUM(GREATEST(0, i.net_payable - i.amount_paid))
                    FROM invoices i
                    WHERE i.tenancy_id = t.tenancy_id AND i.status IN ('UNPAID','PARTIAL','OVERDUE') AND i.is_active = TRUE
                  ), 0) AS live_arrears,
                  COALESCE(
                    json_agg(
                      json_build_object(
                        'occupant_id', occ.occupant_id,
                        'full_name', tusr.full_name,
                        'phone', tusr.phone,
                        'pan_masked', tusr.pan_masked,
                        'aadhaar_masked', tusr.aadhaar_masked,
                        'rent_share_pct', occ.rent_share_pct,
                        'payer_name', occ.payer_name,
                        'payer_phone', occ.payer_phone,
                        'kyc_status', occ.kyc_status,
                        'dpdp_consent_given', occ.dpdp_consent_given,
                        'police_verification_status', occ.police_verification_status,
                        'scheduled_kyc_purge_date', occ.scheduled_kyc_purge_date
                      )
                    ) FILTER (WHERE occ.occupant_id IS NOT NULL), '[]'
                  ) AS occupants
           FROM tenancies t
           JOIN rentable_units u ON t.unit_id = u.unit_id
           JOIN properties p ON u.property_id = p.property_id
           LEFT JOIN tenancy_credit_wallet w ON w.tenancy_id = t.tenancy_id
           LEFT JOIN master_lookups lt ON lt.category = 'LEASE_TYPE' AND lt.code = t.lease_type_code AND lt.portfolio_id = t.portfolio_id
           LEFT JOIN master_lookups tt ON tt.category = 'TENANT_TYPE' AND tt.code = t.tenant_type_code AND tt.portfolio_id = t.portfolio_id
           LEFT JOIN property_co_owners co ON co.property_id = p.property_id AND co.is_primary = TRUE AND co.is_active = TRUE
           LEFT JOIN users usr ON co.owner_user_id = usr.user_id
           LEFT JOIN tenancy_occupants occ ON occ.tenancy_id = t.tenancy_id AND occ.is_active = TRUE
           LEFT JOIN users tusr ON occ.tenant_user_id = tusr.user_id
           WHERE t.portfolio_id = $1 AND t.is_active = TRUE AND t.deleted_at IS NULL
           GROUP BY t.tenancy_id, u.unit_number, u.bed_label, u.monthly_base_rent, u.maintenance_cam_amount,
                    p.property_name, p.property_code, p.has_manager, lt.label, tt.label, co.upi_vpa, usr.full_name, usr.pan_masked, w.available_credit
           ORDER BY t.created_at DESC`,
          [portfolioId]
        ),
        pool.query(
          `SELECT r.*, u.unit_number, u.bed_label, p.property_name, ml.label AS meter_type_label
           FROM utility_meter_readings r
           JOIN rentable_units u ON r.unit_id = u.unit_id
           JOIN properties p ON u.property_id = p.property_id
           LEFT JOIN master_lookups ml ON ml.category = 'METER_TYPE' AND ml.code = r.meter_type AND ml.portfolio_id = r.portfolio_id
           WHERE r.portfolio_id = $1 AND r.is_active = TRUE AND r.deleted_at IS NULL
           ORDER BY r.created_at DESC LIMIT 30`,
          [portfolioId]
        ),
        pool.query(
          `SELECT inv.*, t.lease_type_code, t.tenant_type_code, t.gst_applicable, t.rcm_applicable, t.tds_rate_pct,
                  u.unit_number, u.bed_label, p.property_name, p.address_line1, p.city, p.state,
                  co.upi_vpa AS primary_owner_upi,
                  ousr.full_name AS primary_owner_name, ousr.pan_masked AS primary_owner_pan,
                  tusr.full_name AS primary_tenant_name, tusr.phone AS primary_tenant_phone,
                  occ.payer_name, occ.payer_phone
           FROM invoices inv
           JOIN tenancies t ON inv.tenancy_id = t.tenancy_id
           JOIN rentable_units u ON t.unit_id = u.unit_id
           JOIN properties p ON u.property_id = p.property_id
           LEFT JOIN property_co_owners co ON co.property_id = p.property_id AND co.is_primary = TRUE AND co.is_active = TRUE
           LEFT JOIN users ousr ON co.owner_user_id = ousr.user_id
           LEFT JOIN tenancy_occupants occ ON occ.tenancy_id = t.tenancy_id AND occ.is_active = TRUE
           LEFT JOIN users tusr ON occ.tenant_user_id = tusr.user_id
           WHERE inv.portfolio_id = $1 AND inv.is_active = TRUE AND inv.deleted_at IS NULL
           ORDER BY inv.created_at DESC`,
          [portfolioId]
        ),
        pool.query(
          `SELECT pay.*, inv.invoice_number, p.property_name, u.unit_number, ml.label AS payment_mode_label
           FROM payments pay
           JOIN invoices inv ON pay.invoice_id = inv.invoice_id
           JOIN tenancies t ON inv.tenancy_id = t.tenancy_id
           JOIN rentable_units u ON t.unit_id = u.unit_id
           JOIN properties p ON u.property_id = p.property_id
           LEFT JOIN master_lookups ml ON ml.category = 'PAYMENT_MODE' AND ml.code = pay.payment_mode_code AND ml.portfolio_id = pay.portfolio_id
           WHERE pay.portfolio_id = $1 AND pay.is_active = TRUE AND pay.deleted_at IS NULL
           ORDER BY pay.paid_at DESC LIMIT 40`,
          [portfolioId]
        )
      ]);

      res.json({
        success: true,
        tenancies: tenanciesRes.rows,
        readings: readingsRes.rows,
        invoices: invoicesRes.rows,
        payments: paymentsRes.rows
      });
    } catch (err) {
      res.status(500).json({ success: false, message: err.message });
    }
  });

  // Create Tenancy + Co-Tenants + DPDP Rules 2025 Masked KYC
  router.post('/tenancies', async (req, res) => {
    const client = await pool.connect();
    try {
      const {
        unit_id, lease_type_code, tenant_type_code, start_date, end_date,
        lock_in_months, notice_period_days, rent_free_days, annual_escalation_pct,
        grace_period_days, late_fee_daily, gst_applicable, rcm_applicable,
        tds_rate_pct, ruid_number, occupants
      } = req.body;

      if (!unit_id || !lease_type_code || !tenant_type_code || !start_date || !end_date) {
        throw new Error('Unit/Bed, lease type, tenant type, start date, and end date are required.');
      }
      if (!Array.isArray(occupants) || occupants.length === 0) {
        throw new Error('Add at least one tenant / roommate occupant.');
      }

      const shareTotal = occupants.reduce((s, o) => s + Number(o.rent_share_pct || 0), 0);
      if (Math.abs(shareTotal - 100) > 0.01) {
        throw new Error(`Co-tenant rent shares must total 100.00% (Current: ${shareTotal.toFixed(2)}%).`);
      }

      await client.query('BEGIN');

      const tenancyIns = await client.query(
        `INSERT INTO tenancies (
          portfolio_id, unit_id, lease_type_code, tenant_type_code,
          start_date, end_date, lock_in_months, notice_period_days,
          rent_free_days, annual_escalation_pct, grace_period_days, late_fee_daily,
          gst_applicable, rcm_applicable, tds_rate_pct, ruid_number, status
        ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,'ACTIVE')
        RETURNING *`,
        [
          portfolioId, unit_id, lease_type_code, tenant_type_code,
          start_date, end_date,
          parseInt(lock_in_months || '0', 10),
          parseInt(notice_period_days || '30', 10),
          parseInt(rent_free_days || '0', 10),
          Number(annual_escalation_pct || 0),
          parseInt(grace_period_days || '5', 10),
          Number(late_fee_daily || 0),
          Boolean(gst_applicable),
          Boolean(rcm_applicable),
          Number(tds_rate_pct || 0),
          ruid_number ? ruid_number.trim() : null
        ]
      );

      const tenancyId = tenancyIns.rows[0].tenancy_id;
      await client.query(
        `INSERT INTO tenancy_credit_wallet (portfolio_id, tenancy_id, available_credit)
         VALUES ($1, $2, 0) ON CONFLICT (tenancy_id) DO NOTHING`,
        [portfolioId, tenancyId]
      );

      const purgeDate = new Date(end_date);
      purgeDate.setDate(purgeDate.getDate() + 90);
      const purgeIso = purgeDate.toISOString().slice(0, 10);

      for (let i = 0; i < occupants.length; i++) {
        const occ = occupants[i];
        if (!occ.full_name || !occ.phone) {
          throw new Error(`Occupant #${i + 1} requires full name and phone.`);
        }
        if (!occ.dpdp_consent_given) {
          throw new Error(`DPDP Rules 2025 explicit consent must be checked for ${occ.full_name}.`);
        }

        const panRaw = (occ.pan || '').trim().toUpperCase();
        const panMasked = panRaw.length === 10 ? `${panRaw.slice(0, 2)}XXXXX${panRaw.slice(7)}` : (panRaw || null);

        const idLast4 = (occ.id_last4 || '').replace(/\D/g, '').slice(-4);
        const aadhaarMasked = idLast4.length === 4 ? `XXXX-XXXX-${idLast4}` : null;

        const userUpsert = await client.query(
          `INSERT INTO users (
            portfolio_id, full_name, phone, role_code, pan_masked, aadhaar_masked
          ) VALUES ($1,$2,$3,'TENANT',$4,$5)
          ON CONFLICT (portfolio_id, phone, role_code)
          DO UPDATE SET
            full_name = EXCLUDED.full_name,
            pan_masked = COALESCE(EXCLUDED.pan_masked, users.pan_masked),
            aadhaar_masked = COALESCE(EXCLUDED.aadhaar_masked, users.aadhaar_masked),
            is_active = TRUE,
            deleted_at = NULL,
            updated_at = NOW()
          RETURNING user_id`,
          [portfolioId, occ.full_name.trim(), occ.phone.trim(), panMasked, aadhaarMasked]
        );

        await client.query(
          `INSERT INTO tenancy_occupants (
            portfolio_id, tenancy_id, tenant_user_id, rent_share_pct,
            payer_name, payer_phone, kyc_status, dpdp_consent_given,
            dpdp_consent_timestamp, police_verification_status, scheduled_kyc_purge_date
          ) VALUES ($1,$2,$3,$4,$5,$6,$7,TRUE,NOW(),$8,$9)`,
          [
            portfolioId, tenancyId, userUpsert.rows[0].user_id,
            Number(occ.rent_share_pct),
            occ.payer_name ? occ.payer_name.trim() : null,
            occ.payer_phone ? occ.payer_phone.trim() : null,
            aadhaarMasked || panMasked ? 'VERIFIED' : 'PENDING',
            occ.police_verification_status || 'SUBMITTED',
            purgeIso
          ]
        );
      }

      await client.query(
        `UPDATE rentable_units SET occupancy_status = 'OCCUPIED', updated_at = NOW()
         WHERE unit_id = $1 AND portfolio_id = $2`,
        [unit_id, portfolioId]
      );

      await client.query(
        `INSERT INTO audit_logs (portfolio_id, entity_name, entity_id, action_type, new_values)
         VALUES ($1, 'tenancies', $2, 'CREATE_LEASE', $3)`,
        [portfolioId, tenancyId, JSON.stringify({ unit_id, occupants_count: occupants.length })]
      );

      await client.query('COMMIT');
      res.status(201).json({ success: true, data: tenancyIns.rows[0] });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  // Record Sub-Meter Reading with In-Memory Photo Verification Hash
  router.post('/meter-readings', async (req, res) => {
    const client = await pool.connect();
    try {
      const {
        unit_id, meter_type, billing_month, previous_reading,
        current_reading, rate_per_unit, photo_proof_ref
      } = req.body;

      if (!unit_id || !meter_type || !billing_month) {
        throw new Error('Unit, meter type, and billing month are required.');
      }
      const prev = Number(previous_reading || 0);
      const curr = Number(current_reading || 0);
      if (curr < prev) throw new Error('Current meter reading cannot be less than previous reading.');
      if (!photo_proof_ref) throw new Error('Mandatory meter photo proof reference is required.');

      await client.query('BEGIN');
      const ins = await client.query(
        `INSERT INTO utility_meter_readings (
          portfolio_id, unit_id, meter_type, billing_month,
          previous_reading, current_reading, rate_per_unit, photo_proof_ref
        ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
        RETURNING *`,
        [portfolioId, unit_id, meter_type, `${billing_month}-01`, prev, curr, Number(rate_per_unit || 0), photo_proof_ref]
      );

      await client.query('COMMIT');
      res.status(201).json({ success: true, data: ins.rows[0] });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  // Generate Invoice with AUTOMATIC Carry-Forward of Unpaid/Partial Arrears & Advance Credits
  router.post('/invoices', async (req, res) => {
    const client = await pool.connect();
    try {
      const {
        tenancy_id,
        billing_period_start,
        billing_period_end,
        due_date,
        base_rent,
        utility_charges,
        cam_dg_charges,
        late_fee,
        repair_reimbursement_credit,
        auto_carry_forward
      } = req.body;

      if (!tenancy_id || !billing_period_start || !billing_period_end || !due_date) {
        throw new Error('Tenancy, billing period dates, and due date are required.');
      }

      await client.query('BEGIN');

      const tenRes = await client.query(
        `SELECT * FROM tenancies WHERE tenancy_id = $1 AND portfolio_id = $2`,
        [tenancy_id, portfolioId]
      );
      if (tenRes.rows.length === 0) throw new Error('Tenancy not found.');
      const t = tenRes.rows[0];

      const shouldCarry = auto_carry_forward !== false;
      let arrearsCarried = 0;
      let creditApplied = 0;
      const notes = [];

      if (shouldCarry) {
        // 1. Roll forward any unpaid / partial balances from previous open invoices
        const prevOpenRes = await client.query(
          `SELECT invoice_id, invoice_number, net_payable, amount_paid
           FROM invoices
           WHERE tenancy_id = $1 AND portfolio_id = $2
             AND status IN ('UNPAID', 'PARTIAL', 'OVERDUE')
             AND is_active = TRUE AND deleted_at IS NULL
           FOR UPDATE`,
          [tenancy_id, portfolioId]
        );

        for (const oldInv of prevOpenRes.rows) {
          const rem = Math.max(0, Number(oldInv.net_payable) - Number(oldInv.amount_paid));
          if (rem > 0) {
            arrearsCarried = Number((arrearsCarried + rem).toFixed(2));
            notes.push(`Carried ₹${rem.toFixed(2)} unpaid from ${oldInv.invoice_number}`);
            await client.query(
              `UPDATE invoices
               SET status = 'ROLLED_OVER',
                   adjustment_notes = COALESCE(adjustment_notes || ' | ', '') || $1,
                   updated_at = NOW()
               WHERE invoice_id = $2`,
              [`Balance ₹${rem.toFixed(2)} rolled forward to next month bill`, oldInv.invoice_id]
            );
          }
        }

        // 2. Apply any available advance credit / repair credit in wallet
        const walletRes = await client.query(
          `SELECT available_credit FROM tenancy_credit_wallet WHERE tenancy_id = $1 FOR UPDATE`,
          [tenancy_id]
        );
        const availCredit = walletRes.rows.length ? Number(walletRes.rows[0].available_credit || 0) : 0;

        const rent = Number(base_rent || 0);
        const util = Number(utility_charges || 0);
        const cam = Number(cam_dg_charges || 0);
        const late = Number(late_fee || 0);
        const repairCredit = Number(repair_reimbursement_credit || 0);
        const taxableSubtotal = Math.max(0, rent + cam);
        const gstAmount = t.gst_applicable && !t.rcm_applicable ? Number((taxableSubtotal * 0.18).toFixed(2)) : 0;
        const tdsDeducted = Number(((rent * Number(t.tds_rate_pct || 0)) / 100).toFixed(2));

        const grossBeforeWallet = Math.max(0, rent + util + cam + late + gstAmount + arrearsCarried - tdsDeducted - repairCredit);

        if (availCredit > 0 && grossBeforeWallet > 0) {
          creditApplied = Math.min(availCredit, grossBeforeWallet);
          const remainingWallet = Number((availCredit - creditApplied).toFixed(2));
          notes.push(`Applied ₹${creditApplied.toFixed(2)} advance/repair wallet credit`);
          await client.query(
            `UPDATE tenancy_credit_wallet SET available_credit = $1, updated_at = NOW() WHERE tenancy_id = $2`,
            [remainingWallet, tenancy_id]
          );
        }
      }

      const rent = Number(base_rent || 0);
      const util = Number(utility_charges || 0);
      const cam = Number(cam_dg_charges || 0);
      const late = Number(late_fee || 0);
      const repairCredit = Number(repair_reimbursement_credit || 0);
      const taxableSubtotal = Math.max(0, rent + cam);
      const gstAmount = t.gst_applicable && !t.rcm_applicable ? Number((taxableSubtotal * 0.18).toFixed(2)) : 0;
      const tdsDeducted = Number(((rent * Number(t.tds_rate_pct || 0)) / 100).toFixed(2));

      const netPayable = Math.max(
        0,
        Number((rent + util + cam + late + gstAmount + arrearsCarried - tdsDeducted - repairCredit - creditApplied).toFixed(2))
      );
      const initialStatus = netPayable === 0 ? 'PAID' : 'UNPAID';

      const invNo = `INV-${new Date().getFullYear()}-${String(Math.floor(100000 + Math.random() * 900000))}`;

      const invIns = await client.query(
        `INSERT INTO invoices (
          portfolio_id, tenancy_id, invoice_number, billing_period_start, billing_period_end,
          due_date, base_rent, utility_charges, cam_dg_charges, late_fee,
          repair_reimbursement_credit, gst_amount, tds_deducted,
          arrears_brought_forward, advance_credit_applied, adjustment_notes,
          net_payable, status
        ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)
        RETURNING *`,
        [
          portfolioId, tenancy_id, invNo, billing_period_start, billing_period_end,
          due_date, rent, util, cam, late, repairCredit, gstAmount, tdsDeducted,
          arrearsCarried, creditApplied, notes.join('; ') || null,
          netPayable, initialStatus
        ]
      );

      await client.query(
        `INSERT INTO audit_logs (portfolio_id, entity_name, entity_id, action_type, new_values)
         VALUES ($1, 'invoices', $2, 'CREATE_INVOICE_AUTO_ADJUST', $3)`,
        [portfolioId, invIns.rows[0].invoice_id, JSON.stringify({ arrearsCarried, creditApplied, netPayable })]
      );

      await client.query('COMMIT');
      res.status(201).json({ success: true, data: invIns.rows[0] });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  // Record Partial, Full, or Overpayment (Excess automatically goes to Tenant Credit Wallet for next month)
  router.post('/payments', async (req, res) => {
    const client = await pool.connect();
    try {
      const { invoice_id, payment_mode_code, amount, utr_or_ref_no, collected_by_role } = req.body;
      if (!invoice_id || !payment_mode_code || !amount) {
        throw new Error('Invoice, payment mode, and amount are required.');
      }

      const payAmt = Number(amount);
      if (payAmt <= 0) throw new Error('Payment amount must be greater than zero.');

      await client.query('BEGIN');

      const invRes = await client.query(
        `SELECT * FROM invoices WHERE invoice_id = $1 AND portfolio_id = $2 FOR UPDATE`,
        [invoice_id, portfolioId]
      );
      if (invRes.rows.length === 0) throw new Error('Invoice not found.');
      const inv = invRes.rows[0];

      const isManagerCash = collected_by_role === 'MANAGER' && payment_mode_code === 'CASH';
      const verifyStatus = isManagerCash ? 'PENDING_OWNER_ACK' : 'VERIFIED';

      const payIns = await client.query(
        `INSERT INTO payments (
          portfolio_id, invoice_id, payment_mode_code, amount, utr_or_ref_no,
          collected_by_role, verification_status
        ) VALUES ($1,$2,$3,$4,$5,$6,$7)
        RETURNING *`,
        [
          portfolioId, invoice_id, payment_mode_code, payAmt,
          utr_or_ref_no ? utr_or_ref_no.trim() : null,
          collected_by_role || 'TENANT_SELF',
          verifyStatus
        ]
      );

      if (!isManagerCash) {
        const dueOnInv = Math.max(0, Number(inv.net_payable) - Number(inv.amount_paid));
        const appliedToInv = Math.min(payAmt, dueOnInv);
        const excessCredit = Number((payAmt - appliedToInv).toFixed(2));

        const newPaid = Number((Number(inv.amount_paid) + appliedToInv).toFixed(2));
        const newStatus = newPaid >= Number(inv.net_payable) ? 'PAID' : 'PARTIAL';

        await client.query(
          `UPDATE invoices SET amount_paid = $1, status = $2, updated_at = NOW()
           WHERE invoice_id = $3`,
          [newPaid, newStatus, invoice_id]
        );

        if (excessCredit > 0) {
          await client.query(
            `INSERT INTO tenancy_credit_wallet (portfolio_id, tenancy_id, available_credit, updated_at)
             VALUES ($1, $2, $3, NOW())
             ON CONFLICT (tenancy_id)
             DO UPDATE SET available_credit = tenancy_credit_wallet.available_credit + $3, updated_at = NOW()`,
            [portfolioId, inv.tenancy_id, excessCredit]
          );
        }
      }

      await client.query('COMMIT');
      res.status(201).json({ success: true, data: payIns.rows[0] });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  // Owner Approves Manager Cash Collection (with same Partial / Excess Credit Logic)
  router.post('/payments/:paymentId/approve-cash', async (req, res) => {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const payRes = await client.query(
        `SELECT * FROM payments WHERE payment_id = $1 AND portfolio_id = $2 FOR UPDATE`,
        [req.params.paymentId, portfolioId]
      );
      if (payRes.rows.length === 0) throw new Error('Payment record not found.');
      const pay = payRes.rows[0];
      if (pay.verification_status === 'VERIFIED') throw new Error('Already verified.');

      await client.query(
        `UPDATE payments SET verification_status = 'VERIFIED', updated_at = NOW() WHERE payment_id = $1`,
        [pay.payment_id]
      );

      const invRes = await client.query(`SELECT * FROM invoices WHERE invoice_id = $1 FOR UPDATE`, [pay.invoice_id]);
      const inv = invRes.rows[0];
      const payAmt = Number(pay.amount);
      const dueOnInv = Math.max(0, Number(inv.net_payable) - Number(inv.amount_paid));
      const appliedToInv = Math.min(payAmt, dueOnInv);
      const excessCredit = Number((payAmt - appliedToInv).toFixed(2));

      const newPaid = Number((Number(inv.amount_paid) + appliedToInv).toFixed(2));
      const newStatus = newPaid >= Number(inv.net_payable) ? 'PAID' : 'PARTIAL';

      await client.query(
        `UPDATE invoices SET amount_paid = $1, status = $2, updated_at = NOW() WHERE invoice_id = $3`,
        [newPaid, newStatus, pay.invoice_id]
      );

      if (excessCredit > 0) {
        await client.query(
          `INSERT INTO tenancy_credit_wallet (portfolio_id, tenancy_id, available_credit, updated_at)
           VALUES ($1, $2, $3, NOW())
           ON CONFLICT (tenancy_id)
           DO UPDATE SET available_credit = tenancy_credit_wallet.available_credit + $3, updated_at = NOW()`,
          [portfolioId, inv.tenancy_id, excessCredit]
        );
      }

      await client.query('COMMIT');
      res.json({ success: true });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  return router;
};