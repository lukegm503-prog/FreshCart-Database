# Designing a Grocery Chain Database in PostgreSQL

A relational database for FreshCart Market, a fictional grocery chain in the San Antonio area. It connects the supply chain (supplier orders, deliveries, store stock) with customer data (Rewards members, sales in three channels, digital coupons), so every sale and every delivery updates the same store inventory. I wrote it for a database design course at Trinity University in Fall 2026. The course followed Jukic's *Database Systems* textbook and used PostgreSQL with DBeaver.

![Logical ER model](docs/er_logical.png)

## Results

- **13 tables built from the ER model.** They have 54 named constraints: 13 primary keys, 18 foreign keys, 6 unique constraints and 17 checks. There are also 2 triggers for a rule that spans two tables.
- **257 rows of sample data.** Every table has at least 10 rows, covering 10 stores, 20 products, 22 sales and 14 supplier shipments. The rows link up across tables, so each worked example in the data flow document matches the stock, prices and coupons in the data.
- **25 of 25 integrity checks pass.** [`sql/02_integrity_tests.sql`](sql/02_integrity_tests.sql) makes 20 attempts to break a business rule, such as overselling stock, recording a guest delivery order, or receiving the same shipment twice. The database stops all 20. The other 5 checks confirm the sample data follows the rules that only the application can enforce. The script changes no data.
- **Three reports a manager can act on.** [`sql/03_reports.sql`](sql/03_reports.sql) answers a business question from each part of the chain:
  - **Store reorder report:** 18 products are under 20 units across the 10 stores. Open shipments already cover 7 of them; the other 11 need an order, and each row lists the supplier contact to call.
  - **Supplier delivery performance:** 3 of the 6 received shipments arrived late. Two suppliers were late on their only delivery, so they rank first.
  - **Channel demand by store:** sales, units and revenue after coupons for each store and channel over the latest 30 days. Coupons took 6.1% off gross sales.
- **Six business events written out in SQL.** [`docs/data_flow.md`](docs/data_flow.md) shows which tables each event changes and the transaction it runs: ordering from a supplier, a shipping notice, receiving goods, a cancelled order, an in-store sale, and a pickup or delivery order.

## Design choices

- **One shipment row covers the order and the delivery.** A shipment is created as Ordered and later moves to In Transit, Received or Cancelled. A check ties the received date to the Received status, so an open order can never show a received date.
- **Prices are copied at the time of the transaction.** `sale_item.unit_price` and `shipment_item.unit_cost` keep the price actually charged or agreed. Past sales stay correct after a price changes.
- **Totals are not stored.** Shipment cost and sale totals are calculated from their line items, so they can't fall out of step with them.
- **Members are optional, but only in store.** Guests can check out at the register. Pickup and delivery orders must belong to a Rewards member, which a check on `sale` enforces.
- **Mobile orders are their own table.** A pickup or delivery order has a one-to-one link to its sale, plus a scheduled time and, for delivery only, an address. A check can see only one row, and the channel lives in `sale` while the address lives in `mobile_order`, so two triggers enforce the rule that only deliveries have an address.
- **Nothing is deleted in normal operation.** Cancelled orders keep their rows, and foreign keys block deleting a shipment that has items, so the purchasing history stays complete.

## Limitations

- **Three rules need the application.** They span tables in a way no constraint can check: a coupon must be used within its offer dates, a coupon's product must be on the sale, and a product must be stocked at the store that sells it. The data flow document has the application check them inside the same transaction, and the test script confirms the sample data follows them.
- **Hand-off times aren't recorded.** Mobile orders store the scheduled time, not when the order was actually picked up or delivered. A `fulfilled_time` column would add it.
- **The sample data is small and invented.** It is enough to test every rule and relationship, so the report results show how the queries work, not real sales patterns.

## How to run

You need PostgreSQL (any recent version) and a SQL client such as DBeaver or `psql`.

1. Create an empty database.
2. Run [`sql/01_build_database.sql`](sql/01_build_database.sql). It creates the tables and triggers, loads the sample data in one transaction, and finishes with a row count for each table. It drops earlier copies first, so you can run it again at any time.
3. Run [`sql/02_integrity_tests.sql`](sql/02_integrity_tests.sql). It returns three result sets, and every row should start with PASS.
4. Run [`sql/03_reports.sql`](sql/03_reports.sql). The output each query should give is written in the comment below it.

With `psql`:

```
createdb freshcart
psql -d freshcart -f sql/01_build_database.sql
psql -d freshcart -f sql/02_integrity_tests.sql
psql -d freshcart -f sql/03_reports.sql
```

In DBeaver, open each file in the SQL editor and use Execute SQL Script (Alt+X).

## Repository structure

| File | What it is |
| --- | --- |
| `sql/01_build_database.sql` | Creates the 13 tables, their constraints and the 2 triggers, then loads the sample data |
| `sql/02_integrity_tests.sql` | Tries to break each business rule and checks the sample data, reporting PASS or FAIL; changes no data |
| `sql/03_reports.sql` | Store reorder report, supplier delivery performance, and channel demand by store, each with its expected output |
| `docs/data_flow.md` | The six business events: which tables each one changes and the SQL it runs |
| `docs/FreshCart_Database_Design.pdf` | Design document: business description, requirements, conceptual and logical ER models, triggers, all 257 sample rows |
| `docs/er_conceptual.png`, `docs/er_logical.png` | The two ER diagrams at full size |
| `docs/source/` | The original Word versions of both documents |

**Tools:** PostgreSQL, PL/pgSQL, DBeaver

---

Luke Morris | Business Analytics, Trinity University
