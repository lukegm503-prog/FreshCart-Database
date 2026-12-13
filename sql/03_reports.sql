/* =============================================================================
   Author:   Luke Morris
   Project:  FreshCart Market Database (Database Design Project, Increment 2)
   File:     03_reports.sql
   Purpose:  The three queries requested in the Increment 1 feedback. Each one
             answers a business question from the business description and
             returns a list a manager can act on directly: names and IDs, plus
             the contact details needed for the next step.

   How to run: run 01_build_database.sql first, then execute
   this script in the same database. The output of each query against the
   sample data is shown in the comment that follows it.
   ============================================================================= */


/* -----------------------------------------------------------------------------
   Query 1. Store Reorder Report (Inventory Management)
   Business question: At each store, which products are below 20 units on
   hand, how many units are already on the way, and whom do we call to order
   more?

   How it works:
   - inventory is joined to store, product, category, and supplier for the
     names and the supplier's contact details.
   - A LEFT OUTER JOIN brings in shipment items on open shipments (status
     Ordered or In Transit) bound for the same store. Products with nothing on
     order still appear, with 0 units on order.
   - SUM with GROUP BY adds the units across open shipments, and next_step
     says whether the open shipments are enough to bring the product back to
     20 units.
   ----------------------------------------------------------------------------- */
SELECT st.store_id,
       st.store_name                                      AS store,
       p.product_id,
       p.product_name                                     AS product,
       c.category_name                                    AS category,
       i.qty_on_hand                                      AS units_on_hand,
       COALESCE(SUM(si.quantity), 0)                      AS units_on_order,
       i.qty_on_hand + COALESCE(SUM(si.quantity), 0)      AS units_after_delivery,
       CASE
           WHEN COALESCE(SUM(si.quantity), 0) = 0 THEN 'Place an order'
           WHEN i.qty_on_hand + SUM(si.quantity) < 20 THEN 'Order more'
           ELSE 'Covered by open shipment'
       END                                                AS next_step,
       sup.supplier_name                                  AS supplier,
       sup.contact_name                                   AS supplier_contact,
       sup.phone                                          AS supplier_phone
FROM inventory i
     JOIN store st     ON st.store_id = i.store_id
     JOIN product p    ON p.product_id = i.product_id
     JOIN category c   ON c.category_id = p.category_id
     JOIN supplier sup ON sup.supplier_id = p.supplier_id
     LEFT OUTER JOIN (shipment_item si
                      JOIN shipment sh
                        ON sh.shipment_id = si.shipment_id
                       AND sh.status IN ('Ordered', 'In Transit'))
       ON si.product_id = i.product_id
      AND sh.store_id = i.store_id
WHERE i.qty_on_hand < 20
GROUP BY st.store_id, st.store_name, p.product_id, p.product_name, c.category_name,
         i.qty_on_hand, sup.supplier_name, sup.contact_name, sup.phone
ORDER BY st.store_name, units_on_hand;

/* Output against the sample data:
    store_id |     store      | product_id |       product        |    category    | units_on_hand | units_on_order | units_after_delivery |        next_step         |          supplier          | supplier_contact | supplier_phone
   ----------+----------------+------------+----------------------+----------------+---------------+----------------+----------------------+--------------------------+----------------------------+------------------+----------------
           1 | Alamo Heights  |         17 | Sliced Turkey Breast | Deli           |             9 |              0 |                    9 | Place an order           | Riverwalk Deli Provisions  | Hector Salinas   | 210-555-0152
           1 | Alamo Heights  |          7 | Flour Tortillas      | Bakery         |            12 |             60 |                   72 | Covered by open shipment | Lone Star Pantry Foods     | Greg Holloway    | 512-555-0134
           1 | Alamo Heights  |          3 | Whole Milk           | Dairy & Eggs   |            18 |             48 |                   66 | Covered by open shipment | Pecan Creek Dairy          | Tom Becker       | 830-555-0117
           6 | Boerne         |          8 | Sourdough Bread      | Bakery         |            13 |             30 |                   43 | Covered by open shipment | Old Mission Bakery         | Lucia Flores     | 210-555-0188
          10 | Helotes        |          8 | Sourdough Bread      | Bakery         |            10 |              0 |                   10 | Place an order           | Old Mission Bakery         | Lucia Flores     | 210-555-0188
          10 | Helotes        |         18 | Pimento Cheese       | Deli           |            14 |             30 |                   44 | Covered by open shipment | Riverwalk Deli Provisions  | Hector Salinas   | 210-555-0152
           4 | Medical Center |          5 | Ground Beef 80/20    | Meat & Seafood |            17 |              0 |                   17 | Place an order           | Medina River Meats         | Ray Castillo     | 210-555-0163
           4 | Medical Center |         19 | Paper Towels         | Household      |            18 |              0 |                   18 | Place an order           | Brazos Home Goods          | Karen Lutz       | 254-555-0108
           5 | New Braunfels  |          6 | Chicken Breasts      | Meat & Seafood |             6 |             36 |                   42 | Covered by open shipment | Medina River Meats         | Ray Castillo     | 210-555-0163
           5 | New Braunfels  |         18 | Pimento Cheese       | Deli           |            11 |              0 |                   11 | Place an order           | Riverwalk Deli Provisions  | Hector Salinas   | 210-555-0152
           5 | New Braunfels  |          8 | Sourdough Bread      | Bakery         |            16 |              0 |                   16 | Place an order           | Old Mission Bakery         | Lucia Flores     | 210-555-0188
           9 | San Marcos     |         16 | Trail Mix            | Snacks         |            12 |             24 |                   36 | Covered by open shipment | Mission Trail Snacks       | Priya Shah       | 210-555-0176
           9 | San Marcos     |          2 | Baby Spinach         | Produce        |            17 |              0 |                   17 | Place an order           | Rio Verde Farms            | Elena Garza      | 956-555-0142
           7 | Schertz        |          6 | Chicken Breasts      | Meat & Seafood |            16 |             36 |                   52 | Covered by open shipment | Medina River Meats         | Ray Castillo     | 210-555-0163
           8 | Seguin         |         12 | Mixed Vegetables     | Frozen         |             8 |              0 |                    8 | Place an order           | Gulf Breeze Frozen Foods   | Dana Whitfield   | 361-555-0127
           3 | Southtown      |         14 | Orange Juice         | Beverages      |            15 |              0 |                   15 | Place an order           | Comal Springs Beverage Co. | Marco Ibarra     | 830-555-0193
           3 | Southtown      |          6 | Chicken Breasts      | Meat & Seafood |            19 |              0 |                   19 | Place an order           | Medina River Meats         | Ray Castillo     | 210-555-0163
           2 | Stone Oak      |          8 | Sourdough Bread      | Bakery         |            14 |              0 |                   14 | Place an order           | Old Mission Bakery         | Lucia Flores     | 210-555-0188
   (18 rows)
*/


/* -----------------------------------------------------------------------------
   Query 2. Supplier Delivery Performance (Purchasing / Receiving)
   Business question: For each supplier, how many shipments have we ordered,
   what have they cost, and how many arrived after the expected date?

   How it works:
   - supplier is joined to shipment and shipment_item. LEFT OUTER JOINs keep
     a supplier in the list even if it has no shipments yet.
   - total_cost is the SUM of quantity x unit_cost for every shipment that was
     not cancelled (received and still open).
   - Because each shipment appears once per item after the join, the shipment
     counts use COUNT(DISTINCT ...) so a shipment with two items counts once.
     The late count is a conditional COUNT: CASE keeps only shipments whose
     date_received is after expected_date.
   - pct_late compares late shipments with all received shipments, so a
     supplier with one late delivery out of one stands out from a supplier
     with one late delivery out of ten. It is blank for a supplier with no
     received shipments yet, because there is nothing to measure.
   - Sorted with the most late deliveries first, so problem suppliers lead.
   ----------------------------------------------------------------------------- */
SELECT sup.supplier_id,
       sup.supplier_name                                                       AS supplier,
       sup.contact_name                                                        AS contact,
       sup.phone,
       sup.email,
       COUNT(DISTINCT sh.shipment_id)                                          AS shipments,
       COUNT(DISTINCT CASE WHEN sh.status = 'Received' THEN sh.shipment_id END) AS shipments_received,
       COUNT(DISTINCT CASE WHEN sh.date_received > sh.expected_date
                           THEN sh.shipment_id END)                            AS received_late,
       ROUND(100.0 * COUNT(DISTINCT CASE WHEN sh.date_received > sh.expected_date
                                         THEN sh.shipment_id END)
             / NULLIF(COUNT(DISTINCT CASE WHEN sh.status = 'Received'
                                          THEN sh.shipment_id END), 0), 0)      AS pct_late,
       COALESCE(SUM(CASE WHEN sh.status <> 'Cancelled'
                         THEN si.quantity * si.unit_cost END), 0.00)           AS total_cost
FROM supplier sup
     LEFT OUTER JOIN shipment sh       ON sh.supplier_id = sup.supplier_id
     LEFT OUTER JOIN shipment_item si  ON si.shipment_id = sh.shipment_id
GROUP BY sup.supplier_id, sup.supplier_name, sup.contact_name, sup.phone, sup.email
ORDER BY received_late DESC, pct_late DESC NULLS LAST, total_cost DESC;

/* Output against the sample data:
    supplier_id |          supplier          |    contact     |    phone     |             email              | shipments | shipments_received | received_late | pct_late | total_cost
   -------------+----------------------------+----------------+--------------+--------------------------------+-----------+--------------------+---------------+----------+------------
              6 | Gulf Breeze Frozen Foods   | Dana Whitfield | 361-555-0127 | orders@gulfbreezefrozen.com    |         1 |                  1 |             1 |      100 |     169.20
              7 | Comal Springs Beverage Co. | Marco Ibarra   | 830-555-0193 | sales@comalspringsbev.com      |         1 |                  1 |             1 |      100 |      70.80
              1 | Rio Verde Farms            | Elena Garza    | 956-555-0142 | orders@rioverdefarms.com       |         2 |                  2 |             1 |       50 |     309.20
              3 | Pecan Creek Dairy          | Tom Becker     | 830-555-0117 | sales@pecancreekdairy.com      |         2 |                  1 |             0 |        0 |     299.40
              5 | Lone Star Pantry Foods     | Greg Holloway  | 512-555-0134 | orders@lonestarpantry.com      |         2 |                  1 |             0 |        0 |     250.68
              2 | Medina River Meats         | Ray Castillo   | 210-555-0163 | orders@medinarivermeats.com    |         2 |                  0 |             0 |          |     390.60
              9 | Riverwalk Deli Provisions  | Hector Salinas | 210-555-0152 | deli@riverwalkprovisions.com   |         1 |                  0 |             0 |          |      78.00
              8 | Mission Trail Snacks       | Priya Shah     | 210-555-0176 | orders@missiontrailsnacks.com  |         1 |                  0 |             0 |          |      74.40
              4 | Old Mission Bakery         | Lucia Flores   | 210-555-0188 | wholesale@oldmissionbakery.com |         1 |                  0 |             0 |          |      70.50
             10 | Brazos Home Goods          | Karen Lutz     | 254-555-0108 | orders@brazoshomegoods.com     |         1 |                  0 |             0 |          |       0.00
   (10 rows)
*/


/* -----------------------------------------------------------------------------
   Query 3. Channel Demand by Store (Demand Planning)
   Business question: Over the last 30 days, how much did each store sell
   through each channel (in store, pickup, delivery), in sales, units, and
   revenue after coupons?

   How it works:
   - The 30-day window ends with the most recent day of recorded sales, so the
     report returns the latest month whenever it is run against this sample
     data. On live data, where sales are recorded every day, this is the last
     30 days; replace the subquery with CURRENT_DATE + 1 to tie it to the clock.
   - Units and gross sales are totaled per sale from sale_item first, and
     coupon discounts are totaled per sale through a LEFT OUTER JOIN from sale
     through clipped_coupon to coupon. Totaling each one separately before
     joining them matters: joining sale_item and clipped_coupon to sale at the
     same time would repeat each item once per coupon and overstate revenue.
   - The results are then summed by store and channel (GROUP BY on two
     columns). Net revenue is gross sales minus redeemed coupon discounts.
   ----------------------------------------------------------------------------- */
WITH report_period AS (
    SELECT MAX(sale_datetime)::date + 1 AS end_day          -- first day after the window
    FROM sale
),
sale_totals AS (
    SELECT si.sale_id,
           SUM(si.quantity)                 AS units,
           SUM(si.quantity * si.unit_price) AS gross_sales
    FROM sale_item si
    GROUP BY si.sale_id
),
coupon_totals AS (
    SELECT s.sale_id,
           COALESCE(SUM(c.discount_amount), 0.00) AS discounts
    FROM sale s
         LEFT OUTER JOIN clipped_coupon cc ON cc.redeemed_sale_id = s.sale_id
         LEFT OUTER JOIN coupon c          ON c.coupon_id = cc.coupon_id
    GROUP BY s.sale_id
)
SELECT st.store_id,
       st.store_name                         AS store,
       s.channel,
       COUNT(*)                              AS sales,
       SUM(t.units)                          AS units_sold,
       SUM(t.gross_sales)                    AS gross_sales,
       SUM(ct.discounts)                     AS coupon_discounts,
       SUM(t.gross_sales) - SUM(ct.discounts) AS net_revenue
FROM sale s
     JOIN store st          ON st.store_id = s.store_id
     JOIN sale_totals t     ON t.sale_id = s.sale_id
     JOIN coupon_totals ct  ON ct.sale_id = s.sale_id
     CROSS JOIN report_period rp
WHERE s.sale_datetime >= rp.end_day - 30
  AND s.sale_datetime <  rp.end_day
GROUP BY st.store_id, st.store_name, s.channel
ORDER BY st.store_name, net_revenue DESC;

/* Output against the sample data (window: September 16 to October 15, 2026):
    store_id |     store      | channel  | sales | units_sold | gross_sales | coupon_discounts | net_revenue
   ----------+----------------+----------+-------+------------+-------------+------------------+-------------
           1 | Alamo Heights  | In-Store |     3 |          7 |       32.43 |             2.00 |       30.43
           1 | Alamo Heights  | Delivery |     1 |          5 |       23.95 |             1.00 |       22.95
           6 | Boerne         | In-Store |     1 |          3 |       14.97 |             1.00 |       13.97
           6 | Boerne         | Pickup   |     1 |          2 |       11.48 |             1.00 |       10.48
          10 | Helotes        | Delivery |     1 |          2 |       13.78 |             2.00 |       11.78
           4 | Medical Center | In-Store |     1 |          7 |       14.53 |             0.00 |       14.53
           4 | Medical Center | Delivery |     1 |          3 |        9.07 |             0.50 |        8.57
           5 | New Braunfels  | Delivery |     1 |          4 |       18.76 |             2.00 |       16.76
           5 | New Braunfels  | In-Store |     1 |          2 |        8.98 |             0.00 |        8.98
           9 | San Marcos     | Pickup   |     1 |          3 |       12.27 |             0.75 |       11.52
           9 | San Marcos     | In-Store |     1 |          2 |        8.78 |             0.00 |        8.78
           7 | Schertz        | Delivery |     1 |          3 |       16.47 |             1.50 |       14.97
           7 | Schertz        | In-Store |     1 |          3 |        6.17 |             0.00 |        6.17
           8 | Seguin         | In-Store |     1 |          3 |       11.57 |             0.00 |       11.57
           3 | Southtown      | Delivery |     1 |          3 |       22.97 |             2.00 |       20.97
           3 | Southtown      | Pickup   |     1 |          2 |       11.98 |             2.75 |        9.23
           3 | Southtown      | In-Store |     1 |          4 |        8.06 |             0.00 |        8.06
           2 | Stone Oak      | Pickup   |     1 |          4 |       16.56 |             0.50 |       16.06
           2 | Stone Oak      | Delivery |     1 |          2 |        7.98 |             0.00 |        7.98
           2 | Stone Oak      | In-Store |     1 |          2 |        7.98 |             0.00 |        7.98
   (20 rows)
*/
