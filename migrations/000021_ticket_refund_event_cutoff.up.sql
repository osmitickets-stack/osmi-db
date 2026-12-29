-- A5.1.22: preserve the event end known when a ticket was sold.
-- Historical rows remain NULL and require manual review for voluntary refunds.
ALTER TABLE billing.ticket_price_snapshots
  ADD COLUMN event_ends_at_at_sale timestamptz,
  ADD COLUMN event_timezone_at_sale global.timezone_name;
