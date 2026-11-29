insert into users (id, email, password_hash) values ('model-test', 'model@test', 'test');
insert into articles (id, author_id, title, body) values ('model-test', 'model-test', 'typed model', '');
alter table articles add column teaser text
