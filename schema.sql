-- ختمة — سكيمة قاعدة البيانات على Supabase
-- الصق الملف ده كله في SQL Editor واضغط Run مرة واحدة.

create table if not exists public.khatma_shops (
  slug text primary key,
  name text not null,
  area text default '',
  stamps int not null default 8,
  reward text not null default 'حلاقة مجانية',
  pin text not null,
  initial text default '',
  created_at timestamptz not null default now()
);

create table if not exists public.khatma_customers (
  slug text not null references public.khatma_shops(slug) on delete cascade,
  phone text not null,
  name text default '',
  stamps int not null default 0,
  total int not null default 0,
  rewards int not null default 0,
  last timestamptz,
  primary key (slug, phone)
);

alter table public.khatma_shops enable row level security;
alter table public.khatma_customers enable row level security;
-- مفيش policies: الجداول مقفولة على anon، وكل الوصول من الدوال تحت.

create or replace function public.khatma_shop(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.khatma_shops;
begin
  select * into s from khatma_shops where slug = p->>'slug';
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  return jsonb_build_object('ok', true, 'shop', jsonb_build_object(
    'slug', s.slug, 'name', s.name, 'area', s.area, 'stamps', s.stamps,
    'reward', s.reward, 'initial', coalesce(nullif(s.initial,''), left(s.name,1))));
end $$;

create or replace function public.khatma_card(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.khatma_shops; c public.khatma_customers;
begin
  select * into s from khatma_shops where slug = p->>'slug';
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  insert into khatma_customers(slug, phone) values (p->>'slug', p->>'phone')
    on conflict (slug, phone) do nothing;
  select * into c from khatma_customers where slug = p->>'slug' and phone = p->>'phone';
  return jsonb_build_object('ok', true,
    'shop', jsonb_build_object('slug', s.slug, 'name', s.name, 'area', s.area, 'stamps', s.stamps,
      'reward', s.reward, 'initial', coalesce(nullif(s.initial,''), left(s.name,1))),
    'customer', jsonb_build_object('phone', c.phone, 'name', coalesce(c.name,''),
      'stamps', c.stamps, 'total', c.total, 'rewards', c.rewards,
      'last', coalesce(extract(epoch from c.last)*1000, 0)));
end $$;

create or replace function public.khatma_stamp(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.khatma_shops; c public.khatma_customers;
begin
  select * into s from khatma_shops where slug = p->>'slug';
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  if s.pin <> (p->>'pin') then return jsonb_build_object('ok', false, 'error', 'pin'); end if;
  insert into khatma_customers(slug, phone) values (p->>'slug', p->>'phone')
    on conflict (slug, phone) do nothing;
  update khatma_customers set stamps = stamps + 1, total = total + 1, last = now()
    where slug = p->>'slug' and phone = p->>'phone' returning * into c;
  return jsonb_build_object('ok', true,
    'shop', jsonb_build_object('slug', s.slug, 'name', s.name, 'area', s.area, 'stamps', s.stamps,
      'reward', s.reward, 'initial', coalesce(nullif(s.initial,''), left(s.name,1))),
    'customer', jsonb_build_object('phone', c.phone, 'name', coalesce(c.name,''),
      'stamps', c.stamps, 'total', c.total, 'rewards', c.rewards,
      'last', coalesce(extract(epoch from c.last)*1000, 0)));
end $$;

create or replace function public.khatma_redeem(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.khatma_shops; c public.khatma_customers;
begin
  select * into s from khatma_shops where slug = p->>'slug';
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  if s.pin <> (p->>'pin') then return jsonb_build_object('ok', false, 'error', 'pin'); end if;
  update khatma_customers set stamps = 0, rewards = rewards + 1, last = now()
    where slug = p->>'slug' and phone = p->>'phone' returning * into c;
  if c is null then return jsonb_build_object('ok', false, 'error', 'nocustomer'); end if;
  return jsonb_build_object('ok', true,
    'shop', jsonb_build_object('slug', s.slug, 'name', s.name, 'area', s.area, 'stamps', s.stamps,
      'reward', s.reward, 'initial', coalesce(nullif(s.initial,''), left(s.name,1))),
    'customer', jsonb_build_object('phone', c.phone, 'name', coalesce(c.name,''),
      'stamps', c.stamps, 'total', c.total, 'rewards', c.rewards,
      'last', coalesce(extract(epoch from c.last)*1000, 0)));
end $$;

create or replace function public.khatma_admin(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.khatma_shops; list jsonb; n int; st int; rw int;
begin
  select * into s from khatma_shops where slug = p->>'slug';
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  if s.pin <> (p->>'pin') then return jsonb_build_object('ok', false, 'error', 'pin'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('phone', phone, 'name', coalesce(name,''),
           'stamps', stamps, 'total', total, 'rewards', rewards,
           'last', coalesce(extract(epoch from last)*1000, 0)) order by coalesce(last, 'epoch'::timestamptz) desc), '[]'::jsonb),
         count(*), coalesce(sum(total),0), coalesce(sum(rewards),0)
    into list, n, st, rw from khatma_customers where slug = p->>'slug';
  return jsonb_build_object('ok', true,
    'shop', jsonb_build_object('slug', s.slug, 'name', s.name, 'area', s.area, 'stamps', s.stamps,
      'reward', s.reward, 'initial', coalesce(nullif(s.initial,''), left(s.name,1))),
    'customers', list,
    'stats', jsonb_build_object('customers', n, 'stamps', st, 'rewards', rw));
end $$;

create or replace function public.khatma_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.khatma_shops; q jsonb := coalesce(p->'patch', '{}'::jsonb);
begin
  select * into s from khatma_shops where slug = p->>'slug';
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  if s.pin <> (p->>'pin') then return jsonb_build_object('ok', false, 'error', 'pin'); end if;
  update khatma_shops set
    name = coalesce(q->>'name', name),
    area = coalesce(q->>'area', area),
    stamps = coalesce((q->>'stamps')::int, stamps),
    reward = coalesce(q->>'reward', reward),
    pin = coalesce(q->>'pin', pin)
  where slug = p->>'slug' returning * into s;
  return jsonb_build_object('ok', true,
    'shop', jsonb_build_object('slug', s.slug, 'name', s.name, 'area', s.area, 'stamps', s.stamps,
      'reward', s.reward, 'initial', coalesce(nullif(s.initial,''), left(s.name,1))));
end $$;

create or replace function public.khatma_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare q jsonb := coalesce(p->'shop','{}'::jsonb); s public.khatma_shops; sl text;
begin
  sl := regexp_replace(btrim(coalesce(q->>'name','')), '\s+', '-', 'g');
  if sl = '' then sl := 'shop-' || floor(extract(epoch from now()))::text; end if;
  sl := left(sl, 28);
  if exists(select 1 from khatma_shops where slug = sl) then
    return jsonb_build_object('ok', false, 'error', 'exists');
  end if;
  insert into khatma_shops(slug, name, area, stamps, reward, pin, initial)
    values (sl, q->>'name', coalesce(q->>'area',''), coalesce((q->>'stamps')::int, 8),
            coalesce(q->>'reward','حلاقة مجانية'), q->>'pin', left(q->>'name',1))
    returning * into s;
  return jsonb_build_object('ok', true,
    'shop', jsonb_build_object('slug', s.slug, 'name', s.name, 'area', s.area, 'stamps', s.stamps,
      'reward', s.reward, 'initial', coalesce(nullif(s.initial,''), left(s.name,1))));
end $$;

grant execute on function public.khatma_shop(jsonb), public.khatma_card(jsonb), public.khatma_stamp(jsonb),
  public.khatma_redeem(jsonb), public.khatma_admin(jsonb), public.khatma_save(jsonb), public.khatma_create(jsonb)
  to anon, authenticated;

-- بيانات المحل التجريبي
insert into khatma_shops(slug, name, area, stamps, reward, pin, initial)
values ('demo','صالون المينا','السويس — حي الأربعين',8,'حلاقة مجانية','1234','م')
on conflict (slug) do nothing;

insert into khatma_customers(slug, phone, name, stamps, total, rewards, last)
select 'demo', '0100000' || lpad((i+11)::text, 4, '0'), n, (i*3)%9, (i*3)%9, case when i%5=0 then 1 else 0 end,
       now() - ((14-i) || ' days')::interval
from (values (0,'أحمد سعيد'),(1,'محمود عبد الله'),(2,'كريم فتحي'),(3,'مصطفى حسن'),(4,'يوسف إبراهيم'),
             (5,'عمر خالد'),(6,'طارق سمير'),(7,'هشام رجب'),(8,'سيد علي'),(9,'نادر فؤاد'),
             (10,'بلال منصور'),(11,'إسلام عادل'),(12,'زياد شعبان'),(13,'رامي مصطفى')) as t(i,n)
on conflict (slug, phone) do nothing;
