const express = require('express');

module.exports = function createModulesFGHIRouter(pool, portfolioId) {
  const router = express.Router();

  router.get('/overview', async (req, res) => {
    try {
      const [ticketsRes, noticesRes, pnlRes, auditRes, leadsRes, gateRes] = await Promise.all([
        pool.query(
          `SELECT mt.*, p.property_name, u.unit_number, u.bed_label, ml.label AS category_label
           FROM maintenance_tickets mt
           JOIN properties p ON mt.property_id = p.property_id
           LEFT JOIN rentable_units u ON mt.unit_id = u.unit_id
           LEFT JOIN master_lookups ml ON ml.category = 'TICKET_CATEGORY' AND ml.code = mt.category_code AND ml.portfolio_id = mt.portfolio_id
           WHERE mt.portfolio_id = $1 AND mt.is_active = TRUE AND mt.deleted_at IS NULL
           ORDER BY mt.created_at DESC LIMIT 40`,
          [portfolioId]
        ),
        pool.query(
          `SELECT n.*, p.property_name, u.unit_number, ml.label AS notice_type_label
           FROM property_notices n
           JOIN properties p ON n.property_id = p.property_id
           LEFT JOIN rentable_units u ON n.unit_id = u.unit_id
           LEFT JOIN master_lookups ml ON ml.category = 'NOTICE_TYPE' AND ml.code = n.notice_type_code AND ml.portfolio_id = n.portfolio_id
           WHERE n.portfolio_id = $1 AND n.is_active = TRUE AND n.deleted_at IS NULL
           ORDER BY n.created_at DESC LIMIT 30`,
          [portfolioId]
        ),
        pool.query(
          `SELECT
             p.property_id,
             p.property_name,
             p.property_code,
             COALESCE((
               SELECT SUM(pay.amount)
               FROM payments pay
               JOIN invoices inv ON pay.invoice_id = inv.invoice_id
               JOIN tenancies t ON inv.tenancy_id = t.tenancy_id
               JOIN rentable_units u ON t.unit_id = u.unit_id
               WHERE u.property_id = p.property_id AND pay.verification_status = 'VERIFIED' AND pay.is_active = TRUE
             ), 0) AS gross_collected_rent,
             COALESCE((
               SELECT SUM(mt.actual_cost)
               FROM maintenance_tickets mt
               WHERE mt.property_id = p.property_id AND mt.is_active = TRUE
             ), 0) AS maintenance_expense,
             COALESCE((
               SELECT json_agg(
                 json_build_object(
                   'owner_name', usr.full_name,
                   'owner_phone', usr.phone,
                   'pan_masked', usr.pan_masked,
                   'is_nri', usr.is_nri,
                   'ownership_pct', co.ownership_pct,
                   'upi_vpa', co.upi_vpa,
                   'bank_account_masked', co.bank_account_masked
                 )
               )
               FROM property_co_owners co
               JOIN users usr ON co.owner_user_id = usr.user_id
               WHERE co.property_id = p.property_id AND co.is_active = TRUE
             ), '[]') AS co_owners
           FROM properties p
           WHERE p.portfolio_id = $1 AND p.is_active = TRUE AND p.deleted_at IS NULL
           ORDER BY p.property_name ASC`,
          [portfolioId]
        ),
        pool.query(
          `SELECT * FROM audit_logs WHERE portfolio_id = $1 ORDER BY created_at DESC LIMIT 40`,
          [portfolioId]
        ),
        pool.query(
          `SELECT l.*, p.property_name, u.unit_number, u.bed_label
           FROM leads_showings l
           JOIN properties p ON l.property_id = p.property_id
           LEFT JOIN rentable_units u ON l.unit_id = u.unit_id
           WHERE l.portfolio_id = $1 AND l.is_active = TRUE AND l.deleted_at IS NULL
           ORDER BY l.created_at DESC LIMIT 40`,
          [portfolioId]
        ),
        pool.query(
          `SELECT g.*, p.property_name, u.unit_number, ml.label AS pass_type_label
           FROM visitor_gate_logs g
           JOIN properties p ON g.property_id = p.property_id
           LEFT JOIN rentable_units u ON g.unit_id = u.unit_id
           LEFT JOIN master_lookups ml ON ml.category = 'GATE_PASS_TYPE' AND ml.code = g.pass_type AND ml.portfolio_id = g.portfolio_id
           WHERE g.portfolio_id = $1 AND g.is_active = TRUE
           ORDER BY g.created_at DESC LIMIT 30`,
          [portfolioId]
        )
      ]);

      res.json({
        success: true,
        tickets: ticketsRes.rows,
        notices: noticesRes.rows,
        pnl: pnlRes.rows,
        audits: auditRes.rows,
        leads: leadsRes.rows,
        gate_logs: gateRes.rows
      });
    } catch (err) {
      res.status(500).json({ success: false, message: err.message });
    }
  });

  // Module B: Capture Prospect Lead & Showing Slot
  router.post('/leads', async (req, res) => {
    try {
      const { property_id, unit_id, prospect_name, prospect_phone, tenant_profile, budget_max, food_pref, showing_slot, notes } = req.body;
      if (!property_id || !prospect_name || !prospect_phone) {
        throw new Error('Property, prospect name, and phone are required.');
      }
      const ins = await pool.query(
        `INSERT INTO leads_showings (
          portfolio_id, property_id, unit_id, prospect_name, prospect_phone,
          tenant_profile, budget_max, food_pref, showing_slot, notes
        ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING *`,
        [
          portfolioId, property_id, unit_id || null, prospect_name.trim(), prospect_phone.trim(),
          tenant_profile || 'FAMILY', Number(budget_max || 0), food_pref || 'ANY',
          showing_slot || null, notes ? notes.trim() : null
        ]
      );
      res.status(201).json({ success: true, data: ins.rows[0] });
    } catch (err) {
      res.status(400).json({ success: false, message: err.message });
    }
  });

  // Module D: 1-Click Lease Renewal with Annual Escalation %
  router.post('/tenancies/:tenancyId/renew', async (req, res) => {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const tRes = await client.query(
        `SELECT t.*, u.monthly_base_rent FROM tenancies t
         JOIN rentable_units u ON t.unit_id = u.unit_id
         WHERE t.tenancy_id = $1 AND t.portfolio_id = $2 FOR UPDATE`,
        [req.params.tenancyId, portfolioId]
      );
      if (!tRes.rows.length) throw new Error('Tenancy not found.');
      const t = tRes.rows[0];
      const esc = Number(t.annual_escalation_pct || 5);
      const newRent = Number((Number(t.monthly_base_rent) * (1 + esc / 100)).toFixed(2));

      const nextStart = new Date(t.end_date);
      nextStart.setDate(nextStart.getDate() + 1);
      const nextEnd = new Date(nextStart);
      nextEnd.setMonth(nextEnd.getMonth() + 11);

      await client.query(
        `UPDATE tenancies SET start_date = $1, end_date = $2, updated_at = NOW() WHERE tenancy_id = $3`,
        [nextStart.toISOString().slice(0, 10), nextEnd.toISOString().slice(0, 10), t.tenancy_id]
      );
      await client.query(
        `UPDATE rentable_units SET monthly_base_rent = $1, updated_at = NOW() WHERE unit_id = $2`,
        [newRent, t.unit_id]
      );
      await client.query(
        `INSERT INTO audit_logs (portfolio_id, entity_name, entity_id, action_type, new_values)
         VALUES ($1, 'tenancies', $2, 'RENEW_ESCALATE', $3)`,
        [portfolioId, t.tenancy_id, JSON.stringify({ escalation_pct: esc, newRent })]
      );
      await client.query('COMMIT');
      res.json({ success: true, newRent, escalation_pct: esc });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  // Module E: 1-Click Owner Late-Fee Waiver
  router.post('/invoices/:invoiceId/waive-late-fee', async (req, res) => {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const invRes = await client.query(
        `SELECT * FROM invoices WHERE invoice_id = $1 AND portfolio_id = $2 FOR UPDATE`,
        [req.params.invoiceId, portfolioId]
      );
      if (!invRes.rows.length) throw new Error('Invoice not found.');
      const inv = invRes.rows[0];
      const waived = Number(inv.late_fee || 0);
      if (waived <= 0) throw new Error('No late fee on this invoice to waive.');

      const newNet = Math.max(0, Number((Number(inv.net_payable) - waived).toFixed(2)));
      const newStatus = Number(inv.amount_paid) >= newNet ? 'PAID' : inv.status;

      await client.query(
        `UPDATE invoices SET late_fee = 0, net_payable = $1, status = $2,
         adjustment_notes = COALESCE(adjustment_notes || ' | ', '') || $3, updated_at = NOW()
         WHERE invoice_id = $4`,
        [newNet, newStatus, `Owner waived late fee ₹${waived.toFixed(2)}`, inv.invoice_id]
      );
      await client.query(
        `INSERT INTO audit_logs (portfolio_id, entity_name, entity_id, action_type, new_values)
         VALUES ($1, 'invoices', $2, 'WAIVE_LATE_FEE', $3)`,
        [portfolioId, inv.invoice_id, JSON.stringify({ waived, newNet })]
      );
      await client.query('COMMIT');
      res.json({ success: true });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  // Module F: Log Maintenance Ticket & Optional Emergency Tenant Repair Credit
  router.post('/tickets', async (req, res) => {
    const client = await pool.connect();
    try {
      const { property_id, unit_id, category_code, urgency, description, vendor_name, vendor_phone, actual_cost, paid_by_tenant } = req.body;
      if (!property_id || !category_code || !description) {
        throw new Error('Property, ticket category, and description are required.');
      }
      await client.query('BEGIN');

      let linkedTenancyId = null;
      if (unit_id) {
        const tenRes = await client.query(
          `SELECT tenancy_id FROM tenancies WHERE unit_id = $1 AND status = 'ACTIVE' AND is_active = TRUE LIMIT 1`,
          [unit_id]
        );
        if (tenRes.rows.length) linkedTenancyId = tenRes.rows[0].tenancy_id;
      }

      const cost = Number(actual_cost || 0);
      const shouldCreditTenant = Boolean(paid_by_tenant) && cost > 0 && Boolean(linkedTenancyId);

      const ins = await client.query(
        `INSERT INTO maintenance_tickets (
          portfolio_id, property_id, unit_id, tenancy_id, category_code,
          urgency, description, vendor_name, vendor_phone, actual_cost,
          paid_by_tenant, credited_to_rent, status
        ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13) RETURNING *`,
        [
          portfolioId, property_id, unit_id || null, linkedTenancyId,
          category_code, urgency || 'NORMAL', description.trim(),
          vendor_name ? vendor_name.trim() : null,
          vendor_phone ? vendor_phone.trim() : null,
          cost, Boolean(paid_by_tenant), shouldCreditTenant,
          cost > 0 ? 'RESOLVED' : 'OPEN'
        ]
      );

      if (shouldCreditTenant) {
        await client.query(
          `INSERT INTO tenancy_credit_wallet (portfolio_id, tenancy_id, available_credit, updated_at)
           VALUES ($1, $2, $3, NOW())
           ON CONFLICT (tenancy_id)
           DO UPDATE SET available_credit = tenancy_credit_wallet.available_credit + $3, updated_at = NOW()`,
          [portfolioId, linkedTenancyId, cost]
        );
      }

      await client.query(
        `INSERT INTO audit_logs (portfolio_id, entity_name, entity_id, action_type, new_values)
         VALUES ($1, 'maintenance_tickets', $2, 'CREATE_TICKET', $3)`,
        [portfolioId, ins.rows[0].ticket_id, JSON.stringify({ cost, shouldCreditTenant })]
      );

      await client.query('COMMIT');
      res.status(201).json({ success: true, data: ins.rows[0], credited_to_wallet: shouldCreditTenant });
    } catch (err) {
      await client.query('ROLLBACK');
      res.status(400).json({ success: false, message: err.message });
    } finally {
      client.release();
    }
  });

  router.patch('/tickets/:ticketId/status', async (req, res) => {
    try {
      await pool.query(
        `UPDATE maintenance_tickets SET status = $1, updated_at = NOW() WHERE ticket_id = $2 AND portfolio_id = $3`,
        [req.body.status, req.params.ticketId, portfolioId]
      );
      res.json({ success: true });
    } catch (err) {
      res.status(500).json({ success: false, message: err.message });
    }
  });

  // Module G: 24-Hour Entry Notices & Broadcasts
  router.post('/notices', async (req, res) => {
    const client = await pool.connect();
    try {
      const { property_id, unit_id, notice_type_code, title, message_body, scheduled_at } = req.body;
      if (!property_id || !notice_type_code || !title || !message_body) {
        throw new Error('Property, notice type, title, and message are required.');
      }
      await client.query('BEGIN');
      const ins = await client.query(
        `INSERT INTO property_notices (portfolio_id, property_id, unit_id, notice_type_code, title, message_body, scheduled_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING *`,
        [portfolioId, property_id, unit_id || null, notice_type_code, title.trim(), message_body.trim(), scheduled_at || null]
      );
      await client.query(
        `INSERT INTO audit_logs (portfolio_id, entity_name, entity_id, action_type, new_values)
         VALUES ($1, 'property_notices', $2, 'ISSUE_NOTICE', $3)`,
        [portfolioId, ins.rows[0].notice_id, JSON.stringify({ notice_type_code, title })]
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

  // Module G: Visitor, Overnight PG Guest & Domestic Help Gate Logs
  router.post('/gate-logs', async (req, res) => {
    try {
      const { property_id, unit_id, pass_type, visitor_name, visitor_phone, valid_until } = req.body;
      if (!property_id || !pass_type || !visitor_name) {
        throw new Error('Property, pass type, and visitor/helper name are required.');
      }
      const ins = await pool.query(
        `INSERT INTO visitor_gate_logs (portfolio_id, property_id, unit_id, pass_type, visitor_name, visitor_phone, valid_until)
         VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING *`,
        [portfolioId, property_id, unit_id || null, pass_type, visitor_name.trim(), visitor_phone ? visitor_phone.trim() : null, valid_until || null]
      );
      res.status(201).json({ success: true, data: ins.rows[0] });
    } catch (err) {
      res.status(400).json({ success: false, message: err.message });
    }
  });

  return router;
};