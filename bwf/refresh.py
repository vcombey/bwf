"""Install PostgreSQL notification triggers declared by an application."""

import psycopg
from psycopg import sql


def install(project, database_url):
    if not project.tables:
        return
    with psycopg.connect(database_url, connect_timeout=3) as conn:
        conn.execute("""
            CREATE OR REPLACE FUNCTION public.bwf_notify_refresh() RETURNS trigger
            LANGUAGE plpgsql AS $$
            BEGIN
                PERFORM pg_catalog.pg_notify('bwf_refresh', TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME);
                RETURN NULL;
            END
            $$;
        """)
        for table in sorted(project.tables):
            conn.execute(sql.SQL("""
                CREATE OR REPLACE TRIGGER bwf_refresh
                AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON {}
                FOR EACH STATEMENT EXECUTE FUNCTION public.bwf_notify_refresh()
            """).format(sql.Identifier(*table.split("."))))
