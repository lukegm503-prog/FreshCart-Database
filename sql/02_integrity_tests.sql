/* =============================================================================
   File:     02_integrity_tests.sql
   Purpose:  Tries to break each business rule in the FreshCart database and
             reports whether the database stopped it. Run it after
             01_build_database.sql. Every test runs inside a rolled-back
             subtransaction, so the script changes no data and can be run
             any number of times.

   How to run: execute the whole script (in DBeaver: Alt+X). The three result
   sets return one row per test; every row should start with PASS.
   ============================================================================= */

-- Runs one statement and undoes it. Returns PASS with the database's error
-- message if the statement was rejected, or FAIL if it was allowed.
CREATE OR REPLACE FUNCTION pg_temp.expect_rejected(stmt text) RETURNS text
LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE stmt;
        RAISE EXCEPTION USING MESSAGE = '__allowed__';
    EXCEPTION WHEN others THEN
        IF SQLERRM = '__allowed__' THEN
            RETURN 'FAIL: the statement was allowed';
        END IF;
        RETURN 'PASS: ' || SQLERRM;
    END;
END;
$$;

-- Runs one statement and undoes it. Returns PASS if it changed no rows.
CREATE OR REPLACE FUNCTION pg_temp.expect_no_change(stmt text) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    n integer;
BEGIN
    BEGIN
        EXECUTE stmt;
        GET DIAGNOSTICS n = ROW_COUNT;
        RAISE EXCEPTION USING MESSAGE = '__done__';
    EXCEPTION WHEN others THEN
        IF SQLERRM <> '__done__' THEN
            RETURN 'FAIL: ' || SQLERRM;
        END IF;
    END;
    RETURN CASE WHEN n = 0 THEN 'PASS: 0 rows changed'
                ELSE 'FAIL: ' || n || ' rows changed' END;
END;
$$;

-- Rules enforced by constraints and triggers: each statement must be rejected.
SELECT rule, pg_temp.expect_rejected(stmt) AS result
FROM (VALUES
    ('Stock cannot go below zero (sell 30 chicken breasts at Schertz, 16 on hand)',
     'UPDATE inventory SET qty_on_hand = qty_on_hand - 30 WHERE store_id = 7 AND product_id = 6'),
    ('Pickup and delivery orders need a member',
     'INSERT INTO sale (sale_datetime, channel, payment_method, store_id) VALUES (now(), ''Delivery'', ''Cash'', 1)'),
    ('Unknown payment method',
     'INSERT INTO sale (sale_datetime, channel, payment_method, store_id) VALUES (now(), ''In-Store'', ''Check'', 1)'),
    ('An in-store sale cannot have a mobile order',
     'INSERT INTO mobile_order (scheduled_time, sale_id) VALUES (now(), 1)'),
    ('A sale has at most one mobile order',
     'INSERT INTO mobile_order (scheduled_time, street, city, state, zip, sale_id) VALUES (now(), ''512 Elbel Rd'', ''Schertz'', ''TX'', ''78154'', 19)'),
    ('A pickup order cannot have a delivery address',
     'UPDATE mobile_order SET street = ''1 Main St'', city = ''San Antonio'', state = ''TX'', zip = ''78209'' WHERE sale_id = 3'),
    ('A delivery order needs an address',
     'UPDATE mobile_order SET street = NULL, city = NULL, state = NULL, zip = NULL WHERE sale_id = 19'),
    ('An address has all four parts or none',
     'UPDATE mobile_order SET zip = NULL WHERE sale_id = 19'),
    ('A sale''s channel cannot change in a way that breaks its mobile order',
     'UPDATE sale SET channel = ''Pickup'' WHERE sale_id = 19'),
    ('Only the four shipment statuses are allowed',
     'UPDATE shipment SET status = ''Lost'' WHERE shipment_id = 13'),
    ('An open shipment cannot have a received date',
     'UPDATE shipment SET date_received = DATE ''2026-10-20'' WHERE shipment_id = 13'),
    ('A shipment cannot be expected before it was ordered',
     'UPDATE shipment SET expected_date = DATE ''2026-10-01'' WHERE shipment_id = 13'),
    ('The same product cannot appear twice on one shipment',
     'INSERT INTO shipment_item (shipment_id, product_id, quantity, unit_cost) VALUES (13, 6, 10, 5.45)'),
    ('A shipment with items cannot be deleted',
     'DELETE FROM shipment WHERE shipment_id = 12'),
    ('A member can clip each coupon only once',
     'INSERT INTO clipped_coupon (customer_id, coupon_id, date_clipped) VALUES (1, 10, DATE ''2026-10-13'')'),
    ('A UPC must be exactly 12 digits',
     'INSERT INTO product (upc, product_name, brand, unit_size, current_price, supplier_id, category_id) VALUES (''12345'', ''Test'', ''Test'', ''1 ct'', 1.00, 1, 1)'),
    ('A product needs a real supplier',
     'INSERT INTO product (upc, product_name, brand, unit_size, current_price, supplier_id, category_id) VALUES (''000000000000'', ''Test'', ''Test'', ''1 ct'', 1.00, 99, 1)')
) AS t(rule, stmt);

-- Status checks in the event SQL (docs/data_flow.md): closed shipments are left alone.
SELECT rule, pg_temp.expect_no_change(stmt) AS result
FROM (VALUES
    ('Receiving shipment 8 a second time adds nothing to stock',
     'UPDATE shipment SET status = ''Received'', date_received = CURRENT_DATE WHERE shipment_id = 8 AND status IN (''Ordered'', ''In Transit'')'),
    ('A received shipment cannot be cancelled',
     'UPDATE shipment SET status = ''Cancelled'' WHERE shipment_id = 1 AND status IN (''Ordered'', ''In Transit'')'),
    ('A coupon cannot be redeemed twice',
     'UPDATE clipped_coupon SET redeemed_sale_id = 20 WHERE customer_id = 10 AND coupon_id = 7 AND redeemed_sale_id IS NULL')
) AS t(rule, stmt);

-- Rules that span tables, which the application checks inside each transaction
-- (see Limitations in the README). These queries confirm the sample data
-- follows them: each should find 0 rows that break the rule.
SELECT rule, CASE WHEN violations = 0 THEN 'PASS: 0 rows break the rule'
                  ELSE 'FAIL: ' || violations || ' rows break the rule' END AS result
FROM (
    SELECT 'Coupons are redeemed within their offer dates' AS rule, count(*) AS violations
    FROM clipped_coupon cc
    JOIN coupon c USING (coupon_id)
    JOIN sale s ON s.sale_id = cc.redeemed_sale_id
    WHERE s.sale_datetime::date NOT BETWEEN c.start_date AND c.end_date
    UNION ALL
    SELECT 'A redeemed coupon''s product is on the sale', count(*)
    FROM clipped_coupon cc
    JOIN coupon c USING (coupon_id)
    WHERE cc.redeemed_sale_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM sale_item si
                      WHERE si.sale_id = cc.redeemed_sale_id AND si.product_id = c.product_id)
    UNION ALL
    SELECT 'A coupon is redeemed by the member who clipped it', count(*)
    FROM clipped_coupon cc
    JOIN sale s ON s.sale_id = cc.redeemed_sale_id
    WHERE s.customer_id IS DISTINCT FROM cc.customer_id
    UNION ALL
    SELECT 'A coupon is clipped before it is redeemed', count(*)
    FROM clipped_coupon cc
    JOIN sale s ON s.sale_id = cc.redeemed_sale_id
    WHERE cc.date_clipped > s.sale_datetime::date
    UNION ALL
    SELECT 'Every product sold is stocked at that store', count(*)
    FROM sale_item si
    JOIN sale s USING (sale_id)
    WHERE NOT EXISTS (SELECT 1 FROM inventory i
                      WHERE i.store_id = s.store_id AND i.product_id = si.product_id)
) AS checks;
