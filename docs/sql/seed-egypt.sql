-- Egyptian demo data for DevFest Cairo. Synthetic: all suppliers are fictional.
-- Adds rows only (never updates or deletes); safe to run more than once.

INSERT INTO products (name, category, quantity, supplier, description)
SELECT v.name, v.category, v.quantity, v.supplier, v.description
FROM (VALUES
  ('Solar Panel Benban 450W', 'Energy',     320, 'Aswan Solar Supply (synthetic)',     'Panels for solar farms near Aswan'),
  ('Giza Cotton Bale',        'Textiles',    40, 'Delta Cotton Traders (synthetic)',   'Extra-long-staple Egyptian cotton'),
  ('Nile Medical Kit',        'Healthcare', 600, 'Alexandria Med Logistics (synthetic)', 'First-aid kits for clinics'),
  ('Fiber Router NC-5',       'Telecom',    180, 'Smart Village Networks (synthetic)', 'Fiber routers for the New Administrative Capital')
) AS v(name, category, quantity, supplier, description)
WHERE NOT EXISTS (SELECT 1 FROM products p WHERE p.name = v.name);

INSERT INTO shipments (product_id, destination, status, eta)
SELECT p.id, v.destination, v.status, v.eta::date
FROM (VALUES
  ('Solar Panel Benban 450W', 'Aswan',                       'In Transit via Suez Canal', '2026-12-22'),
  ('Giza Cotton Bale',        'Port of Alexandria',          'Delayed at customs',        '2026-12-20'),
  ('Nile Medical Kit',        'Cairo Downtown',              'Delivered',                 '2026-12-15'),
  ('Fiber Router NC-5',       'New Administrative Capital',  'In Transit',                '2026-12-24')
) AS v(product, destination, status, eta)
JOIN products p ON p.name = v.product
WHERE NOT EXISTS (
  SELECT 1 FROM shipments s WHERE s.product_id = p.id AND s.destination = v.destination
);
