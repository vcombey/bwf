insert into users (id, email, password_hash) values ('00000000-0000-4000-8000-000000000011', 'model@test', 'test');
insert into articles (id, author_id, title, body) values ('00000000-0000-4000-8000-000000000011', '00000000-0000-4000-8000-000000000011', 'typed model', '');
alter table articles add column teaser text
