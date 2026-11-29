create schema audit;
create type audit.state as enum ('open', 'closed');
create table audit.people (id uuid primary key, article_id text references articles(id),
    state audit.state not null, payload jsonb, "display name" text, obsolete boolean);
alter table audit.people drop column obsolete;
alter table audit.people add column parent uuid references audit.people(id);
create table audit.events (id integer primary key) partition by range (id);
create table audit.events_recent partition of audit.events for values from (0) to (100);
create view audit.unpublished as select * from articles;
