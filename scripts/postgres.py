"""Small libpq binding for development tooling; never prints connection strings."""
import ctypes as C
import ctypes.util
import os
from pathlib import Path

class Database:
    def __init__(self, url=None):
        path = os.environ.get('BWF_LIBPQ') or ctypes.util.find_library('pq')
        if not path and Path('/opt/homebrew/opt/libpq/lib/libpq.dylib').exists():
            path = '/opt/homebrew/opt/libpq/lib/libpq.dylib'
        if not path:
            raise RuntimeError('libpq not found; set BWF_LIBPQ')
        self.lib = C.CDLL(path)
        signatures = {
            'PQconnectdb': ([C.c_char_p], C.c_void_p), 'PQstatus': ([C.c_void_p], C.c_int),
            'PQfinish': ([C.c_void_p], None), 'PQexec': ([C.c_void_p,C.c_char_p],C.c_void_p),
            'PQresultStatus': ([C.c_void_p],C.c_int), 'PQclear': ([C.c_void_p],None),
            'PQntuples': ([C.c_void_p],C.c_int), 'PQnfields': ([C.c_void_p],C.c_int),
            'PQgetisnull': ([C.c_void_p,C.c_int,C.c_int],C.c_int),
            'PQgetvalue': ([C.c_void_p,C.c_int,C.c_int],C.c_char_p),
            'PQfname': ([C.c_void_p,C.c_int],C.c_char_p), 'PQftype': ([C.c_void_p,C.c_int],C.c_uint),
            'PQnparams': ([C.c_void_p],C.c_int), 'PQparamtype': ([C.c_void_p,C.c_int],C.c_uint),
            'PQftable': ([C.c_void_p,C.c_int],C.c_uint), 'PQftablecol': ([C.c_void_p,C.c_int],C.c_int),
            'PQprepare': ([C.c_void_p,C.c_char_p,C.c_char_p,C.c_int,C.c_void_p],C.c_void_p),
            'PQdescribePrepared': ([C.c_void_p,C.c_char_p],C.c_void_p),
            'PQexecPrepared': ([C.c_void_p,C.c_char_p,C.c_int,C.c_void_p,C.c_void_p,C.c_void_p,C.c_int],C.c_void_p),
            'PQresultErrorField': ([C.c_void_p,C.c_int],C.c_char_p),
        }
        for name,(args,result) in signatures.items():
            fn=getattr(self.lib,name);fn.argtypes=args;fn.restype=result
        self.connection=self.lib.PQconnectdb((url if url is not None else os.environ.get('DATABASE_URL','')).encode())
        if not self.connection or self.lib.PQstatus(self.connection):
            self.close();raise RuntimeError('PostgreSQL connection failed; set DATABASE_URL')
        self.execute("set statement_timeout='10s'")

    def close(self):
        if getattr(self,'connection',None):
            self.lib.PQfinish(self.connection);self.connection=None

    def checked(self,result, *, describe=False):
        if not result or self.lib.PQresultStatus(result) not in (1,2):
            state=self.lib.PQresultErrorField(result,ord('C')) if result else None
            message=self.lib.PQresultErrorField(result,ord('M')) if result and describe else None
            if result:self.lib.PQclear(result)
            error='PostgreSQL operation failed (SQLSTATE '+(state.decode() if state else 'unknown')+')'
            raise RuntimeError(error+(': '+message.decode() if message else ''))
        return result

    def execute(self,sql):
        return self.rows(self.lib.PQexec(self.connection,sql.encode()))

    def execute_prepared(self, values):
        """Execute the statement prepared by describe with bound text values."""
        params = (C.c_char_p * len(values))(*(value.encode() if value is not None else None for value in values))
        return self.rows(self.lib.PQexecPrepared(self.connection,b'bwf',len(values),params,None,None,0))

    def rows(self,result):
        result=self.checked(result)
        try:
            return [[None if self.lib.PQgetisnull(result,i,j) else self.lib.PQgetvalue(result,i,j).decode()
                     for j in range(self.lib.PQnfields(result))] for i in range(self.lib.PQntuples(result))]
        finally:self.lib.PQclear(result)

    def describe(self,sql, *, origins=False, parameter_oids=()):
        self.execute('deallocate all')
        types=(C.c_uint * len(parameter_oids))(*parameter_oids) if parameter_oids else None
        r=self.checked(self.lib.PQprepare(self.connection,b'bwf',sql.encode(),len(parameter_oids),types), describe=origins);self.lib.PQclear(r)
        r=self.checked(self.lib.PQdescribePrepared(self.connection,b'bwf'), describe=origins)
        try:
            params=[self.lib.PQparamtype(r,i) for i in range(self.lib.PQnparams(r))]
            columns=[]
            for i in range(self.lib.PQnfields(r)):
                column=(self.lib.PQfname(r,i).decode(),self.lib.PQftype(r,i))
                if origins:column+=(self.lib.PQftable(r,i),self.lib.PQftablecol(r,i))
                columns.append(column)
            return params,columns
        finally:self.lib.PQclear(r)

    def analyze(self, sql, params):
        """Get PostgreSQL's analyzed tree and an explicit-column SQL statement."""
        if not hasattr(self, '_server_version'):
            [[version]] = self.execute('show server_version_num')
            self._server_version = int(version)
        if self._server_version < 140000:
            raise ValueError('TypedSQL builds require PostgreSQL 14 or later')
        types = []
        if params:
            oids = ','.join(str(int(oid)) for oid in params)
            types = [name for [name] in self.execute(f"""
                select pg_catalog.format_type(oid, null)
                from unnest(array[{oids}]::oid[]) with ordinality as p(oid, position)
                order by position
            """)]
        self.execute('begin')
        try:
            # BEGIN ATOMIC resolves the original statement, without executing its body.
            self.execute('set local check_function_bodies = off')
            self.execute(f"""
                create function pg_temp.bwf_typed_sql({', '.join(types)})
                returns setof record language sql begin atomic
                {sql}
                ; end
            """)
            # Schema-qualify references when deparsing for a different connection.
            self.execute('set local search_path = pg_catalog')
            [[body, tree]] = self.execute("""
                select pg_get_function_sqlbody(oid), prosqlbody::text from pg_proc
                where pronamespace = pg_my_temp_schema() and proname = 'bwf_typed_sql'
            """)
        finally:
            self.execute('rollback')
        prefix, suffix = 'BEGIN ATOMIC\n', ';\nEND'
        if not body.startswith(prefix) or not body.endswith(suffix):
            raise ValueError('Unexpected PostgreSQL SQL body format')
        return body[len(prefix):-len(suffix)].strip(), tree

    def __enter__(self):return self
    def __exit__(self,*args):self.close()

def literal(text):
    return "'"+text.replace("'","''")+"'"
