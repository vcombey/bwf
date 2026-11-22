#include <libpq-fe.h>

/* One blocking query for the CLI prototype. */
static Term bwf_fetch_note(Env e, Term *args, IoWork *work) {
  (void)work;
  size_t size;
  char *sql = io_cstr(e, args[0], &size);
  const char *url = getenv("DATABASE_URL");
  if (url == NULL || *url == '\0') {
    free(sql);
    return io_fail(e, EINVAL, "DATABASE_URL is required");
  }

  PGconn *connection = PQconnectdb(url);
  if (connection == NULL || PQstatus(connection) != CONNECTION_OK) {
    PQfinish(connection);
    free(sql);
    return io_fail(e, EIO, "PostgreSQL connection failed");
  }

  char *published = io_cstr(e, args[1], &size);
  const char *values[] = {published};
  PGresult *result = PQexecParams(connection, sql, 1, NULL, values, NULL, NULL, 0);
  free(published);
  free(sql);
  Term answer;
  if (result == NULL || PQresultStatus(result) != PGRES_TUPLES_OK ||
      PQnfields(result) != 2 || PQftype(result, 0) != 25 || PQftype(result, 1) != 25 ||
      strcmp(PQfname(result, 0), "heading") || strcmp(PQfname(result, 1), "body")) {
    answer = io_fail(e, EIO, "PostgreSQL query failed or result contract changed");
  } else if (PQntuples(result) == 0) {
    answer = io_done(e, term_pak(CID(None), 0));
  } else {
    // PostgreSQL text cannot contain NUL. Use it to delimit both fields.
    // A leading 0 or 1 distinguishes NULL from an empty string.
    size_t heading_len = PQgetlength(result, 0, 0);
    size_t body_len = PQgetlength(result, 0, 1);
    size_t length = heading_len + body_len + 3;
    char *wire = malloc(length);
    if (wire == NULL) {
      answer = io_fail(e, ENOMEM, NULL);
    } else {
      wire[0] = PQgetisnull(result, 0, 0) ? '0' : '1';
      memcpy(wire + 1, PQgetvalue(result, 0, 0), heading_len);
      wire[heading_len + 1] = '\0';
      wire[heading_len + 2] = PQgetisnull(result, 0, 1) ? '0' : '1';
      memcpy(wire + heading_len + 3, PQgetvalue(result, 0, 1), body_len);
      answer = io_done(e, io_box(e, CID(Some), io_str(e, wire, length)));
      free(wire);
    }
  }
  PQclear(result);
  PQfinish(connection);
  return answer;
}

static void __attribute__((constructor)) bwf_register_note(void) {
  io_eff(CID(fetch), bwf_fetch_note);
}
