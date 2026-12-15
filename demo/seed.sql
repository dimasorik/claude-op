-- Fake shop data for the demo. "Today" is the day the container is created: 42 orders.
create table customers (
  id         serial primary key,
  name       text not null,
  email      text not null,
  created_at timestamptz not null
);

create table orders (
  id          serial primary key,
  customer_id int not null references customers,
  total_cents int not null,
  status      text not null,
  created_at  timestamptz not null
);

insert into customers (name, email, created_at)
select 'Customer ' || g, 'customer' || g || '@example.com', now() - (g || ' days')::interval
from generate_series(1, 200) g;

-- 1500 orders over the previous 60 days
insert into orders (customer_id, total_cents, status, created_at)
select 1 + g % 200, 1000 + (g * 37) % 9000, (array['paid', 'shipped', 'refunded'])[1 + g % 3],
       date_trunc('day', now()) - ((1 + g % 60) || ' days')::interval + ((g * 997) % 86400 || ' seconds')::interval
from generate_series(1, 1500) g;

-- 42 orders today, spread between midnight and now
insert into orders (customer_id, total_cents, status, created_at)
select 1 + (g * 13) % 200, 1500 + (g * 53) % 8000, 'paid',
       date_trunc('day', now()) + (now() - date_trunc('day', now())) * (g / 43.0)
from generate_series(1, 42) g;
