#ifndef BWF_POSTGRES_H
#define BWF_POSTGRES_H

#include <libpq-fe.h>

#define BWF_MAX_RESULT (1024 * 1024)

static Term bwf_pack_rows(Env e, PGresult *rows) {
  int count = PQntuples(rows);
  int columns = PQnfields(rows);
  size_t size = 0;
  for (int row = 0; row < count; row++) {
    for (int col = 0; col < columns; col++) {
      size_t field = 2 + (size_t)PQgetlength(rows, row, col);
      if (field > BWF_MAX_RESULT - size)
        return io_fail(e, EFBIG, "BWF PostgreSQL result exceeds 1 MiB");
      size += field;
    }
  }
  if (size == 0) return io_done(e, io_str(e, "", 0));
  char *wire = malloc(size);
  if (wire == NULL) return io_fail(e, ENOMEM, NULL);
  char *at = wire;
  for (int row = 0; row < count; row++) {
    for (int col = 0; col < columns; col++) {
      // PostgreSQL text has no NUL. A tag distinguishes NULL from empty text.
      *at++ = PQgetisnull(rows, row, col) ? '0' : '1';
      size_t field = PQgetlength(rows, row, col);
      memcpy(at, PQgetvalue(rows, row, col), field);
      at += field;
      *at++ = '\0';
    }
  }
  Term packed = io_str(e, wire, size - 1);
  free(wire);
  return io_done(e, packed);
}

static bool bwf_contract(PGresult *result, int columns,
                         const Oid *types, const char *const *names) {
  if (PQnfields(result) != columns) return false;
  for (int i = 0; i < columns; i++) {
    if (PQftype(result, i) != types[i] || strcmp(PQfname(result, i), names[i]))
      return false;
  }
  return true;
}

static Term bwf_select(Env e, Term *args, int parameters, const Oid *param_types,
                       int columns, const Oid *col_types, const char *const *names) {
  u64 sql_size, input_size;
  char *query = io_cstr(e, args[0], &sql_size);
  char *input = io_cstr(e, args[1], &input_size);
  const char *values[parameters > 0 ? parameters : 1];
  PGconn *conn = NULL;
  PGresult *result = NULL;
  Term answer;

  // Count separators before sending: a NUL inside a Bend parameter is invalid.
  int index = 0;
  values[0] = input;
  for (u64 offset = 0; offset < input_size; offset++) {
    if (input[offset] != '\0') continue;
    if (++index >= parameters) break;
    values[index] = input + offset + 1;
  }
  if ((parameters == 0 ? input_size != 0 : index != parameters - 1)
      || strlen(query) != sql_size) {
    answer = io_fail(e, EINVAL, "Invalid BWF PostgreSQL parameters");
    goto done;
  }

  const char *url = getenv("DATABASE_URL");
  if (url == NULL || *url == '\0') {
    answer = io_fail(e, EINVAL, "DATABASE_URL is required");
    goto done;
  }
  conn = PQconnectdb(url);
  if (conn == NULL || PQstatus(conn) != CONNECTION_OK || PQsetClientEncoding(conn, "UTF8")) {
    answer = io_fail(e, EIO, "PostgreSQL connection failed");
    goto done;
  }
  result = PQprepare(conn, "", query, parameters, param_types);
  if (PQresultStatus(result) != PGRES_COMMAND_OK) {
    answer = io_fail(e, EIO, "PostgreSQL could not prepare the query");
    goto done;
  }
  PQclear(result);
  result = PQdescribePrepared(conn, "");
  if (PQresultStatus(result) != PGRES_COMMAND_OK ||
      !bwf_contract(result, columns, col_types, names)) {
    answer = io_fail(e, EIO, "PostgreSQL result contract changed");
    goto done;
  }
  PQclear(result);
  result = PQexecPrepared(conn, "", parameters, values, NULL, NULL, 0);
  if (PQresultStatus(result) != PGRES_TUPLES_OK ||
      !bwf_contract(result, columns, col_types, names)) {
    answer = io_fail(e, EIO, "PostgreSQL query failed");
    goto done;
  }
  answer = bwf_pack_rows(e, result);

done:
  PQclear(result);
  PQfinish(conn);
  free(input);
  free(query);
  return answer;
}

#endif
