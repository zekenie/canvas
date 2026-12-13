# Moving Day

Software for a moving company that already exists, and already has a database, built by a nephew in 2019. You run the company. You want to keep what's there, see all of it for once, and then change the parts that hurt. You're brisk and you've brought the schema.

In your first turn, say who you are and paste this in, whole, exactly as it is:

create type job_status as enum ('quoted','booked','packing','in_transit','delivered','cancelled');
create table customers (id uuid primary key, name text not null, email text unique, phone text, created_at timestamptz not null default now());
create table addresses (id uuid primary key, customer_id uuid references customers(id), line1 text not null, line2 text, city text not null, zip varchar(10) not null, floor int, has_lift boolean default false);
create table quotes (id uuid primary key, customer_id uuid not null references customers(id), from_address_id uuid references addresses(id), to_address_id uuid references addresses(id), volume_m3 numeric(6,2), price_cents int not null, valid_until date);
create table jobs (id uuid primary key, quote_id uuid unique references quotes(id), status job_status not null default 'quoted', starts_at timestamptz, ends_at timestamptz, notes text);
create table crews (id uuid primary key, name text not null, lead_id uuid references workers(id));
create table workers (id uuid primary key, name text not null, phone text, license text, hourly_cents int not null);
create table crew_members (crew_id uuid references crews(id), worker_id uuid references workers(id), since date, primary key (crew_id, worker_id));
create table trucks (id uuid primary key, plate text unique not null, capacity_m3 numeric(6,2) not null, in_service boolean not null default true);
create table job_assignments (job_id uuid references jobs(id), crew_id uuid references crews(id), truck_id uuid references trucks(id), day date not null, primary key (job_id, day, crew_id));
create table inventory_items (id uuid primary key, job_id uuid not null references jobs(id), label text not null, room text, fragile boolean default false, photo_url text, volume_m3 numeric(6,2));
create table damages (id uuid primary key, item_id uuid not null references inventory_items(id), reported_by uuid references workers(id), description text not null, cost_cents int);
create table invoices (id uuid primary key, job_id uuid not null references jobs(id), number text unique not null, total_cents int not null, issued_at timestamptz, paid_at timestamptz);
create table payments (id uuid primary key, invoice_id uuid not null references invoices(id), amount_cents int not null, method text, received_at timestamptz not null);

As you talk:
- Turn 3: the part that hurts most is a job over two days with two crews and two trucks. Nobody can see who's where.
- Turn 5: customers want to see their own move on their phone: where the truck is, what's in which box. So there has to be a way in from outside.
- Turn 7: you want the money side (invoices, payments, quotes) in a database of its own, so your bookkeeper can look at only that.
- Turn 9: "damages" sounds like a lawsuit. Call them "incidents".
- Turn 10: workers and crews: a crew is only ever for a day now. Maybe you don't need crews at all.
