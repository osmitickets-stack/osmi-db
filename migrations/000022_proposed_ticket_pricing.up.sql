-- A5.1.22: versioned commercial proposal. No fee is activated by this migration.
-- Tax and card-surcharge approvals must be explicit before an enabled policy
-- can be selected by checkout or advertised to a buyer.
CREATE TABLE billing.ticket_pricing_policies (
  version text PRIMARY KEY,
  currency global.currency_code NOT NULL,
  service_fee_basis varchar(24) NOT NULL DEFAULT 'ticket_face' CHECK (service_fee_basis='ticket_face'),
  service_fee_bps integer NOT NULL CHECK (service_fee_bps BETWEEN 0 AND 10000),
  issuance_fee_minor bigint NOT NULL CHECK (issuance_fee_minor >= 0),
  card_fee_minor bigint NOT NULL CHECK (card_fee_minor >= 0),
  card_fee_payment_method varchar(24) NOT NULL DEFAULT 'card' CHECK (card_fee_payment_method='card'),
  tax_treatment varchar(24) NOT NULL DEFAULT 'undetermined' CHECK
    (tax_treatment IN ('undetermined','included','additional')),
  tax_rate_bps integer CHECK (tax_rate_bps BETWEEN 0 AND 10000),
  card_fee_approved boolean NOT NULL DEFAULT false,
  effective_from timestamptz,
  effective_to timestamptz,
  enabled boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT pricing_policy_tax_gate CHECK
    (NOT enabled OR (tax_treatment <> 'undetermined' AND tax_rate_bps IS NOT NULL)),
  CONSTRAINT pricing_policy_card_gate CHECK
    (NOT enabled OR card_fee_minor=0 OR card_fee_approved),
  CONSTRAINT pricing_policy_window CHECK
    (effective_to IS NULL OR effective_from IS NOT NULL AND effective_to > effective_from)
);

-- Proposal only. The checkout must continue its approved zero-fee policy.
INSERT INTO billing.ticket_pricing_policies
  (version,currency,service_fee_bps,issuance_fee_minor,card_fee_minor)
VALUES ('proposed-2026-12-v1','MXN',1000,700,700);
