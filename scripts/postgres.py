"""Small libpq binding for development tooling; never prints connection strings."""
import ctypes as C
import ctypes.util
import json
import os
from pathlib import Path

class Database:
    def __init__(self):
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
            'PQprepare': ([C.c_void_p,C.c_char_p,C.c_char_p,C.c_int,C.c_void_p],C.c_void_p),
            'PQdescribePrepared': ([C.c_void_p,C.c_char_p],C.c_void_p),
            'PQresultErrorField': ([C.c_void_p,C.c_int],C.c_char_p),
        }
        for name,(args,result) in signatures.items():
            fn=getattr(self.lib,name);fn.argtypes=args;fn.restype=result
        self.connection=self.lib.PQconnectdb(os.environ.get('DATABASE_URL','').encode())
        if not self.connection or self.lib.PQstatus(self.connection):
            self.close();raise RuntimeError('PostgreSQL connection failed; set DATABASE_URL')
        self.execute("set statement_timeout='10s'")

    def close(self):
        if getattr(self,'connection',None):
            self.lib.PQfinish(self.connection);self.connection=None

    def checked(self,result):
        if not result or self.lib.PQresultStatus(result) not in (1,2):
            state=self.lib.PQresultErrorField(result,ord('C')) if result else None
            if result:self.lib.PQclear(result)
            raise RuntimeError('PostgreSQL operation failed (SQLSTATE '+(state.decode() if state else 'unknown')+')')
        return result

    def execute(self,sql):
        result=self.checked(self.lib.PQexec(self.connection,sql.encode()))
        try:
            return [[None if self.lib.PQgetisnull(result,i,j) else self.lib.PQgetvalue(result,i,j).decode()
                     for j in range(self.lib.PQnfields(result))] for i in range(self.lib.PQntuples(result))]
        finally:self.lib.PQclear(result)

    def describe(self,sql):
        self.execute('deallocate all')
        r=self.checked(self.lib.PQprepare(self.connection,b'bwf',sql.encode(),0,None));self.lib.PQclear(r)
        r=self.checked(self.lib.PQdescribePrepared(self.connection,b'bwf'))
        try:
            return ([self.lib.PQparamtype(r,i) for i in range(self.lib.PQnparams(r))],
                    [(self.lib.PQfname(r,i).decode(),self.lib.PQftype(r,i)) for i in range(self.lib.PQnfields(r))])
        finally:self.lib.PQclear(r)

    def __enter__(self):return self
    def __exit__(self,*args):self.close()

def literal(text):
    return "'"+text.replace("'","''")+"'"
