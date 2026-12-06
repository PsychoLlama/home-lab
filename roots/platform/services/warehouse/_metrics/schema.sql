-- What the warehouse holds of the metrics archive. Run before every load,
-- so each statement leaves alone what is already there.

create schema if not exists metrics;

-- An hour of one series. Enough is kept to work out the same four for a
-- day or a month: a mean of means is only right weighted by `count`.
create table if not exists metrics.hourly (
  -- The start of the hour.
  time timestamptz not null,

  -- The scrape job, and the metric's name.
  job text not null,
  name text not null,

  -- Every other label: `{"instance": "esp-001"}`.
  labels jsonb not null,

  -- The samples of the hour: how many, and what they came to.
  count integer not null,
  mean double precision not null,
  min double precision not null,
  max double precision not null,

  primary key (job, name, labels, time)
);

-- A panel asks for one metric over a range of time, whatever the job.
create index if not exists hourly_name_time on metrics.hourly (name, time);

-- The files loaded, to tell which are new. One is loaded again when it
-- was written again: `modified` is when, in nanoseconds since 1970.
create table if not exists metrics.file (
  job text not null,
  day date not null,
  modified bigint not null,

  primary key (job, day)
);

-- Whoever is let in may read, and nothing more: not even a table of
-- their own that lasts as long as they stay.
revoke temporary on database warehouse from public;
grant usage on schema metrics to public;
grant select on all tables in schema metrics to public;
