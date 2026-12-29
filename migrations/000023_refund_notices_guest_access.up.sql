-- Refund notices are tied to an immutable status transition. The old generic
-- messages table is reused; no ticket QR or provider refund reference is stored.
ALTER TABLE notifications.messages
  ADD COLUMN refund_audit_id bigint UNIQUE
    REFERENCES billing.refund_request_audit(id) ON DELETE CASCADE,
  ADD COLUMN current_attempt_id uuid,
  ADD COLUMN lease_until timestamptz,
  ADD COLUMN last_event_at timestamptz;

CREATE INDEX refund_notice_due_idx ON notifications.messages(next_retry_at,id)
  WHERE refund_audit_id IS NOT NULL AND status IN ('pending','retrying');
CREATE INDEX refund_notice_lease_idx ON notifications.messages(lease_until,id)
  WHERE refund_audit_id IS NOT NULL AND status IN ('preparing','sending');
CREATE UNIQUE INDEX refund_notice_attempt_idx ON notifications.messages(current_attempt_id)
  WHERE current_attempt_id IS NOT NULL;
CREATE UNIQUE INDEX refund_notice_provider_idx ON notifications.messages(provider_message_id)
  WHERE refund_audit_id IS NOT NULL AND provider_message_id IS NOT NULL;

CREATE OR REPLACE FUNCTION notifications.enqueue_refund_status_notice()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  recipient global.email_address;
  folio text;
  selected text;
  amount_minor bigint;
  currency_code text;
  state_label text;
BEGIN
  IF NEW.to_status NOT IN ('requested','approved','rejected','processing',
                           'succeeded','failed','review_required') THEN
    RETURN NEW;
  END IF;
  SELECT o.customer_email, r.public_uuid::text,
         CASE WHEN NEW.to_status IN ('approved','processing','succeeded')
              THEN COALESCE(r.approved_minor,r.requested_minor)
              ELSE r.requested_minor END,
         o.currency::text
    INTO recipient,folio,amount_minor,currency_code
    FROM billing.refund_requests r JOIN billing.orders o ON o.id=r.order_id
    WHERE r.id=NEW.request_id;
  SELECT string_agg(t.public_uuid::text, ', ' ORDER BY t.public_uuid)
    INTO selected FROM billing.refund_request_tickets rt
    JOIN ticketing.tickets t ON t.id=rt.ticket_id
    WHERE rt.request_id=NEW.request_id;
  state_label := CASE NEW.to_status
    WHEN 'requested' THEN 'Solicitud recibida; los boletos siguen vigentes.'
    WHEN 'approved' THEN 'Solicitud aprobada; aún no se ha confirmado la devolución.'
    WHEN 'rejected' THEN 'Solicitud rechazada; no se ha realizado la devolución.'
    WHEN 'processing' THEN 'Devolución en proceso; el resultado financiero aún no está confirmado.'
    WHEN 'succeeded' THEN 'Devolución confirmada por el proveedor.'
    WHEN 'failed' THEN 'El proveedor informó un fallo; el caso requiere seguimiento.'
    ELSE 'Resultado en revisión; aún no se ha confirmado la devolución.' END;
  INSERT INTO notifications.messages(refund_audit_id,recipient_email,subject,body,
                                     channel,status,attempts,max_attempts,next_retry_at)
  VALUES (NEW.id,recipient,
          'OSMI: seguimiento de devolución ' || folio,
          format(E'Folio: %s\nBoletos: %s\nImporte: %s %s\n%s\n\nConsulta tu cuenta o contacta a soporte de OSMI. Nunca compartas códigos de acceso.',
                 folio,selected,(amount_minor::numeric/100)::numeric(15,2),currency_code,state_label),
          'email','pending',0,5,now())
  ON CONFLICT (refund_audit_id) DO NOTHING;
  RETURN NEW;
END $$;

CREATE TRIGGER refund_status_notice AFTER INSERT ON billing.refund_request_audit
FOR EACH ROW EXECUTE FUNCTION notifications.enqueue_refund_status_notice();

-- The challenge code is high entropy; only its SHA-256 is retained. The
-- temporary session is scoped to one refund request, not an entire order.
CREATE TABLE billing.refund_guest_access (
  request_id bigint PRIMARY KEY REFERENCES billing.refund_requests(id) ON DELETE CASCADE,
  challenge_hash bytea,
  challenge_attempt_id uuid UNIQUE,
  challenge_message_id text,
  challenge_delivery_status text NOT NULL DEFAULT 'pending'
    CHECK (challenge_delivery_status IN ('pending','accepted','acceptance_unknown','delayed','delivered','bounced','complained','rejected')),
  challenge_expires_at timestamptz,
  challenge_attempts smallint NOT NULL DEFAULT 0 CHECK (challenge_attempts BETWEEN 0 AND 5),
  challenge_window_at timestamptz NOT NULL DEFAULT now(),
  challenge_window_count smallint NOT NULL DEFAULT 0 CHECK (challenge_window_count BETWEEN 0 AND 3),
  access_hash bytea,
  access_expires_at timestamptz,
  access_uses smallint NOT NULL DEFAULT 0 CHECK (access_uses BETWEEN 0 AND 20),
  updated_at timestamptz NOT NULL DEFAULT now()
);
