-- Loads one file of the metrics archive, given on standard input: a day of
-- a job, a series to a line, as VictoriaMetrics exports them. `job`, `day`
-- and `modified` say which file it is. Run in one transaction, so a day
-- is replaced whole or left as it was.

create temporary table lines (line jsonb) on commit drop;

-- A line is JSON, and is taken whole: read as CSV, with a quote and a
-- delimiter that no line contains.
\copy lines from pstdin with (format csv, quote e'\x01', delimiter e'\x02')

-- The file holds the whole day, so what the day had is replaced.
delete from metrics.hourly
where job = :'job'
  and time >= :'day'::date
  and time < :'day'::date + 1;

-- Each series is taken apart once, before its samples are: a line is too
-- long to be read again for every one of them.
with series as materialized (
  select
    line -> 'metric' ->> '__name__' as name,
    (line -> 'metric') - '__name__' - 'job' as labels,
    line -> 'values' as "values",
    line -> 'timestamps' as timestamps
  from lines
)
insert into metrics.hourly (time, job, name, labels, count, mean, min, max)
select
  date_bin('1 hour', to_timestamp(sample.milliseconds::bigint / 1000.0), 'epoch'),
  :'job',
  series.name,
  series.labels,
  count(*),
  avg(sample.value::double precision),
  min(sample.value::double precision),
  max(sample.value::double precision)
from
  series,
  rows from (
    jsonb_array_elements_text(series."values"),
    jsonb_array_elements_text(series.timestamps)
  ) as sample (value, milliseconds)

-- A sample that isn't a number is exported as `null`: a series that
-- went away, for one.
where sample.value is not null
group by 1, 2, 3, 4;

insert into metrics.file (job, day, modified)
values (:'job', :'day', :'modified')
on conflict (job, day) do update set modified = excluded.modified;
