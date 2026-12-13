# FreshCart Market Supply Chain Data Flow

Luke Morris

How each business event changes the database, with the SQL for each one. Every example uses rows from the sample data in [`sql/01_build_database.sql`](../sql/01_build_database.sql).

## Overview

Six events change data in FreshCart's supply chain. Four come from the supplier side and two from the customer side, because every sale draws down the same store inventory that shipments refill. In this design a purchase order and its delivery share one row in shipment: the row is created when the store orders and completed when the goods arrive.

| Event                                          | Tables changed                                                  | Operation                                      |
|------------------------------------------------|-----------------------------------------------------------------|------------------------------------------------|
| 1\. Store orders products from a supplier      | shipment, shipment_item                                         | INSERT                                         |
| 2\. Supplier sends a shipping notification     | shipment                                                        | UPDATE                                         |
| 3\. Goods are received                         | shipment, inventory, shipment_item (only if the count is short) | UPDATE; INSERT for a product new to that store |
| 4\. Supplier order is cancelled                | shipment                                                        | UPDATE                                         |
| 5\. Customer buys in store                     | sale, sale_item, inventory, clipped_coupon                      | INSERT, UPDATE                                 |
| 6\. Customer places a pickup or delivery order | sale, mobile_order, sale_item, inventory, clipped_coupon        | INSERT, UPDATE                                 |

No rows are deleted in normal operation. A cancelled order keeps its row with the status Cancelled, so the purchasing history stays complete. The reference tables (supplier, category, product, store, customer, coupon) are read by these events but maintained separately. Every event runs as a single transaction, so it is recorded completely or not at all.

## Event 1: A store orders products from a supplier

Placing an order inserts one shipment row and one shipment_item row per product, in a single transaction. Example from the sample data: on October 15, 2026 the Schertz store ordered 36 packs of chicken breasts from Medina River Meats (shipment 13).

| Table         | Operation                   | Columns and values                                                                                                                                                             |
|---------------|-----------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| shipment      | INSERT                      | shipment_id = next ID (13); order_date = today; expected_date = the date the supplier quotes (Oct 19); status = 'Ordered'; date_received = NULL; supplier_id = 2; store_id = 7 |
| shipment_item | INSERT, one row per product | shipment_id = 13; product_id = 6; quantity = 36; unit_cost = 5.45, the agreed price                                                                                            |

```sql
BEGIN;
INSERT INTO shipment (order_date, expected_date, status, supplier_id, store_id)
VALUES (CURRENT_DATE, CURRENT_DATE + 4, 'Ordered', 2, 7)
RETURNING shipment_id; -- returns 13
INSERT INTO shipment_item (shipment_id, product_id, quantity, unit_cost)
VALUES (13, 6, 36, 5.45);
COMMIT;
```

- The shipment is inserted before its items, because each item's foreign key must point to a shipment that already exists.

- CHECK constraints reject a status outside the four allowed values, an expected date before the order date, and a received date on an order that has not arrived. Quantity and unit cost must be greater than zero.

- The key (shipment_id, product_id) stops the same product from appearing twice on one order.

- One transaction means a shipment is never saved without its items, which keeps the rule that every shipment includes at least one product.

- Inventory does not change yet. Units on order are reported from open shipments, as the Store Reorder Report does.

## Event 2: The supplier sends a shipping notification

A shipping notice updates only the shipment's status, and its expected date if the supplier gives a new one. Example: Medina River Meats shipped New Braunfels' chicken order (shipment 5), due October 14.

| Table    | Operation | Columns and values                                                                               |
|----------|-----------|--------------------------------------------------------------------------------------------------|
| shipment | UPDATE    | status: 'Ordered' to 'In Transit'; expected_date: the supplier's new arrival date, if it changed |

```sql
UPDATE shipment
SET status = 'In Transit', expected_date = DATE '2026-10-14'
WHERE shipment_id = 5 AND status = 'Ordered';
```

- The condition status = 'Ordered' means a notice for an order already received or cancelled changes nothing. The application sees 0 rows updated and reports it, so a closed order is never reopened.

- date_received stays NULL. The received-status CHECK would reject any attempt to record a received date while the shipment is still in transit.

- A new expected date must still fall on or after the order date.

## Event 3: The goods are received

Receiving marks the shipment Received and adds every item's quantity to the store's stock, in one transaction. Example: Gulf Breeze Frozen Foods delivered the Schertz order (shipment 8) on October 15, one day after the expected date.

| Table         | Operation                                                    | Columns and values                                                                                                                   |
|---------------|--------------------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------|
| shipment      | UPDATE                                                       | status: 'Ordered' or 'In Transit' to 'Received'; date_received: NULL to the arrival date (Oct 15)                                    |
| shipment_item | UPDATE, only when the count is short                         | quantity: lowered to the units that actually arrived, so cost and stock reflect what was received                                    |
| inventory     | UPDATE, or INSERT if the store has never stocked the product | qty_on_hand: raised by each item's quantity. Frozen pizza at Schertz went from 5 to 41 (+36) and mixed vegetables from 3 to 27 (+24) |

```sql
BEGIN;
UPDATE shipment
SET status = 'Received', date_received = CURRENT_DATE
WHERE shipment_id = 8 AND status IN ('Ordered', 'In Transit'); -- must update 1 row

INSERT INTO inventory (store_id, product_id, qty_on_hand)
SELECT sh.store_id, si.product_id, si.quantity
FROM shipment sh JOIN shipment_item si ON si.shipment_id = sh.shipment_id
WHERE sh.shipment_id = 8
ON CONFLICT (store_id, product_id)
DO UPDATE SET qty_on_hand = inventory.qty_on_hand + EXCLUDED.qty_on_hand;
COMMIT;
```

- The status update runs first and only for an open shipment. If it updates 0 rows, the delivery was already received or cancelled, and the application rolls back. That keeps the same delivery from being added to stock twice; a test in PostgreSQL confirmed the second attempt changes nothing.

- The UPDATE also locks the shipment row, so two clerks receiving the same delivery at once cannot both add it.

- The received-status CHECK makes status and date_received change together, and the date cannot come before the order date.

- ON CONFLICT adds to the existing stock row, or creates one for a store's first delivery of a product. The inventory primary key guarantees one row per store and product.

- If any step fails, the whole transaction rolls back. Stock never rises without the shipment being marked received, and a shipment is never marked received without its stock.

## Event 4: A supplier order is cancelled

Cancelling changes only the shipment's status; the rows stay so the order history is complete. Example: the Seguin store cancelled its paper towel order from Brazos Home Goods (shipment 12).

| Table         | Operation | Columns and values                                                         |
|---------------|-----------|----------------------------------------------------------------------------|
| shipment      | UPDATE    | status: 'Ordered' or 'In Transit' to 'Cancelled'; date_received stays NULL |
| shipment_item | No change | The items stay as a record of what was ordered                             |
| inventory     | No change | Nothing arrived                                                            |

```sql
UPDATE shipment
SET status = 'Cancelled'
WHERE shipment_id = 12 AND status IN ('Ordered', 'In Transit');
```

- The condition on status stops anyone from cancelling a shipment that was already received, whose units are already in stock.

- The received-status CHECK keeps date_received NULL on a cancelled shipment.

- The order is never deleted. The foreign key from shipment_item to shipment would block deleting a shipment that has items, which protects the purchasing history.

- Reports leave cancelled orders out: the Store Reorder Report counts only Ordered and In Transit units, and Supplier Delivery Performance excludes cancelled orders from total cost.

## Event 5: A customer buys in store

Checkout records the sale and its items, lowers the store's stock, and marks any coupon as redeemed, in one transaction. Example: on October 14 Maria Lopez bought sparkling water and sliced turkey at Alamo Heights and used her \$1.00 turkey coupon (sale 20).

| Table          | Operation                    | Columns and values                                                                                                     |
|----------------|------------------------------|------------------------------------------------------------------------------------------------------------------------|
| sale           | INSERT                       | sale_datetime = now; channel = 'In-Store'; payment_method = 'Credit'; store_id = 1; customer_id = 1 (NULL for a guest) |
| sale_item      | INSERT, one row per product  | quantity, and unit_price = the product's current price at checkout: sparkling water 1 at 4.99, sliced turkey 1 at 6.99 |
| inventory      | UPDATE                       | qty_on_hand lowered by each quantity: sparkling water 41 to 40, sliced turkey 10 to 9                                  |
| clipped_coupon | UPDATE, for each coupon used | redeemed_sale_id: NULL to 20                                                                                           |

```sql
BEGIN;
INSERT INTO sale (sale_datetime, channel, payment_method, store_id, customer_id)
VALUES (now(), 'In-Store', 'Credit', 1, 1)
RETURNING sale_id; -- returns 20
INSERT INTO sale_item (sale_id, product_id, quantity, unit_price)
SELECT 20, product_id, 1, current_price FROM product WHERE product_id IN (13, 17);
UPDATE inventory SET qty_on_hand = qty_on_hand - 1
WHERE store_id = 1 AND product_id IN (13, 17);
UPDATE clipped_coupon SET redeemed_sale_id = 20
WHERE customer_id = 1 AND coupon_id = 10 AND redeemed_sale_id IS NULL;
COMMIT;
```

- The sale is inserted first, because sale_item and clipped_coupon both point to it with foreign keys.

- The CHECK on qty_on_hand stops a sale of more units than the store has. The stock update fails and the whole sale rolls back; in a test, selling 30 chicken breasts at Schertz with 16 on hand was rejected.

- A guest sale leaves customer_id NULL, which the CHECK allows only in store.

- Copying the current price into unit_price keeps past sales correct after prices change.

- The condition redeemed_sale_id IS NULL lets a coupon be redeemed only once, and the key (customer_id, coupon_id) means only a member who clipped it can use it. The application confirms the offer dates and that the coupon's product is on the sale before this update, because those rules span tables.

## Event 6: A customer places a pickup or delivery order

A mobile order is recorded in full when the customer places it in the app, and its items are taken out of stock at that moment to reserve them. Example: on October 13 Mateo Garcia ordered eggs and two frozen pizzas for delivery from the Schertz store and used his \$1.50 pizza coupon (sale 19).

| Table          | Operation                       | Columns and values                                                                                                                       |
|----------------|---------------------------------|------------------------------------------------------------------------------------------------------------------------------------------|
| sale           | INSERT                          | channel = 'Delivery' (or 'Pickup'); payment_method = 'Debit'; store_id = 7; customer_id = 10, which is required for app orders           |
| mobile_order   | INSERT                          | sale_id = 19; scheduled_time = Oct 14, 9:00; street, city, state, zip = '512 Elbel Rd', 'Schertz', 'TX', '78154' (all NULL for a pickup) |
| sale_item      | INSERT, one row per product     | eggs 1 at 3.49; frozen pizza 2 at 6.49                                                                                                   |
| inventory      | UPDATE when the order is placed | qty_on_hand lowered to reserve the items: eggs 49 to 48, frozen pizza 7 to 5                                                             |
| clipped_coupon | UPDATE                          | redeemed_sale_id: NULL to 19                                                                                                             |

```sql
BEGIN;
INSERT INTO sale (sale_datetime, channel, payment_method, store_id, customer_id)
VALUES (now(), 'Delivery', 'Debit', 7, 10)
RETURNING sale_id; -- returns 19
INSERT INTO mobile_order (scheduled_time, street, city, state, zip, sale_id)
VALUES ('2026-10-14 09:00', '512 Elbel Rd', 'Schertz', 'TX', '78154', 19);
INSERT INTO sale_item (sale_id, product_id, quantity, unit_price)
VALUES (19, 4, 1, 3.49), (19, 11, 2, 6.49);
UPDATE inventory SET qty_on_hand = qty_on_hand - 1 WHERE store_id = 7 AND product_id = 4;
UPDATE inventory SET qty_on_hand = qty_on_hand - 2 WHERE store_id = 7 AND product_id = 11;
UPDATE clipped_coupon SET redeemed_sale_id = 19
WHERE customer_id = 10 AND coupon_id = 7 AND redeemed_sale_id IS NULL;
COMMIT;
```

When the order is picked up or delivered, no rows change. The stock was already reserved when the order was placed, and scheduled_time records when the hand-off is due. If FreshCart later wants the actual hand-off time, a fulfilled_time column on mobile_order would hold it.

- The sale is inserted first, because mobile_order, sale_item, and clipped_coupon all reference it.

- The CHECK on sale requires a customer for any pickup or delivery order, and the UNIQUE foreign key allows at most one mobile order per sale.

- The triggers added in this increment allow a mobile order only on a Pickup or Delivery sale, require an address on a delivery, and reject one on a pickup. The address CHECK requires all four parts or none, and a later change to the sale's channel that would break the rule is rejected.

- Reserving stock when the order is placed means the CHECK on qty_on_hand rejects an order the store cannot fill before the customer is told it is confirmed. If two customers order the last unit at the same moment, the second update waits for the first transaction's row lock and then fails the CHECK.

## How the database protects data integrity

Three things work together. Constraints reject bad rows, the order of operations keeps every foreign key valid, and transactions make each event all or nothing.

| Rule                                 | Enforced by                 | What it stops                                                                                                     |
|--------------------------------------|-----------------------------|-------------------------------------------------------------------------------------------------------------------|
| Every reference points to a real row | FOREIGN KEY on all 18 links | A shipment item for a shipment that does not exist                                                                |
| Required facts are always recorded   | NOT NULL                    | A sale with no store, or a mobile order with no scheduled time                                                    |
| No duplicates                        | PRIMARY KEY and UNIQUE      | The same product twice on one order, two stock rows for one product at a store, or two mobile orders for one sale |
| Values make business sense           | CHECK                       | Stock below zero, an unknown shipment status, a received date on an open order, or a guest pickup order           |
| The address matches the channel      | Triggers                    | An address on a pickup or in-store sale, or a delivery with no address                                            |

Order of operations:

1.  Parents before children: a shipment before its items, and a sale before its items, mobile order, and coupon redemption.

2.  Check the current state before changing it. Each status update names the status it expects, and the application stops if 0 rows change.

3.  Record the event before the stock it affects: mark a shipment Received, then add its units.

Transactions:

- Each event runs between BEGIN and COMMIT. If any statement fails, from a constraint, a trigger, or a lost connection, ROLLBACK undoes the whole event, so stock and shipment status never disagree.

- An UPDATE locks the rows it changes until COMMIT. Two clerks or two checkouts working on the same shipment or stock row are therefore handled one at a time.

- A few rules span tables and have no constraint: coupon dates, the coupon's product being on the sale, and a sold product being stocked at that store. The application checks them inside the same transaction, and verification queries confirmed the sample data follows all of them.
