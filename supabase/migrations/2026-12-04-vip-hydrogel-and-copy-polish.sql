-- =========================================================
-- 2026-12-04 — Parches de hidrogel en VIP, shampoo en corte
--              personalizado y pulido de redacción
-- ---------------------------------------------------------
-- - Corte personalizado: añade lavado con shampoo (junto con
--   mascarilla negra).
-- - Servicio VIP y Servicio VIP con barba: añaden parches de
--   hidrogel para los ojos dentro del ritual facial completo.
-- - Redacción uniforme y paralela en todos los servicios.
--
-- Ejecutar en Supabase → SQL Editor. Idempotente.
-- =========================================================

begin;

insert into public.services (id, name, price, duration, meta, description, active, sort) values
  ('corte-personalizado', 'Corte personalizado',   29000,  30, '30 min · corte, shampoo y mascarilla negra',      'Corte con máquina o tijera según tu estilo y necesidades; incluye lavado con shampoo, mascarilla negra, bebida de cortesía y masaje relajante al finalizar.', true, 1),
  ('corte-barba',         'Corte y barba',         37000,  30, '30 min · corte, barba y shampoo',                 'Corte con máquina o tijera según tu estilo y necesidades, más perfilado y arreglo de barba con vapor para un afeitado más suave; incluye lavado con shampoo, bebida de cortesía y masaje relajante al finalizar.', true, 2),
  ('barba',               'Barba',                 17000,  30, '30 min · perfilado, acabado y shampoo',           'Perfilado, arreglo y acabado de barba; incluye lavado con shampoo.', true, 3),
  ('servicio-vip',        'Servicio VIP',          45000,  60, '1 h · corte, shampoo y ritual facial',            'Corte personalizado con lavado con shampoo y ritual facial completo (vapor para abrir poros, exfoliación, mascarilla negra para puntos negros, parches de hidrogel para los ojos e hidratación); incluye masaje relajante y bebida de cortesía.', true, 4),
  ('servicio-vip-barba',  'Servicio VIP con barba',55000,  60, '1 h · corte, barba, shampoo y ritual facial',     'Corte personalizado y arreglo de barba con lavado con shampoo y ritual facial completo (vapor para abrir poros, exfoliación, mascarilla negra para puntos negros, parches de hidrogel para los ojos e hidratación); incluye masaje relajante y bebida de cortesía.', true, 5),
  ('colores-fantasia',    'Colores fantasía',     120000, 120, '2 h · color a elección y shampoo',                'Color a elección con preparación, lavado con shampoo y acabado.', true, 6),
  ('mechas-platinadas',   'Mechas platinadas',    250000, 240, '4 h · incluye corte y shampoo',                   'Platinado por mechas; incluye corte y lavado con shampoo.', true, 7),
  ('platinado-global',    'Platinado global',     250000, 240, '4 h · incluye corte y shampoo',                   'Platinado completo de raíz a puntas; incluye corte y lavado con shampoo.', true, 8)
on conflict (id) do update set
  name        = excluded.name,
  price       = excluded.price,
  duration    = excluded.duration,
  meta        = excluded.meta,
  description = excluded.description,
  active      = excluded.active,
  sort        = excluded.sort;

notify pgrst, 'reload schema';

commit;

-- Verificación posterior en SQL Editor:
-- select id, name, price, duration, meta, description
--   from public.services
--  order by sort;
