-- Revierte solo los permisos adicionales del alta y la gestión de eventos.
BEGIN;
REVOKE INSERT (public_uuid, name, slug, description, logo_url, legal_name, tax_id, tax_id_type,
  country, contact_email, contact_phone, address_line1, address_line2, city, state, postal_code,
  is_verified, is_active, verification_status, total_events, total_tickets_sold, organizer_rating,
  rating_count, social_links, user_id, approval_status, created_at, updated_at)
  ON ticketing.organizers FROM osmi_server_app;
REVOKE UPDATE (approval_status, verification_status, is_verified, is_active)
  ON ticketing.organizers FROM osmi_server_app;
REVOKE USAGE ON SEQUENCE ticketing.organizers_id_seq FROM osmi_server_app;
REVOKE INSERT (table_name, record_id, operation, old_data, new_data, changed_fields, user_id)
  ON audit.data_changes FROM osmi_server_app;
REVOKE USAGE ON SEQUENCE audit.data_changes_id_seq FROM osmi_server_app;
REVOKE INSERT (public_uuid, organizer_id, primary_category_id, venue_id, slug, name,
  short_description, description, event_type, cover_image_url, banner_image_url, gallery_images,
  timezone, starts_at, ends_at, doors_open_at, doors_close_at, venue_name, address_full,
  city, state, country, latitude, longitude, status, visibility, is_featured, is_free,
  max_attendees, min_attendees, tags, age_restriction, requires_approval, allow_reservations,
  reservation_duration_minutes, view_count, favorite_count, share_count, meta_title,
  meta_description, settings, published_at, created_at, updated_at)
  ON ticketing.events FROM osmi_server_app;
REVOKE UPDATE (slug, name, short_description, description, venue_id, venue_name, address_full,
  city, state, country, latitude, longitude, starts_at, ends_at, doors_open_at, doors_close_at,
  status, visibility, is_featured, is_free, max_attendees, tags, settings)
  ON ticketing.events FROM osmi_server_app;
REVOKE USAGE ON SEQUENCE ticketing.events_id_seq FROM osmi_server_app;
COMMIT;
