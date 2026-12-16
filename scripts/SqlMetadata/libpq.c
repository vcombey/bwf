// Build tools use one private connection per process. The compiler also describes named statements.
#include <dlfcn.h>
#include <limits.h>

typedef struct pg_conn PGconn;
typedef struct pg_result PGresult;

static PGconn *metadata_db;
static PGconn *(*metadata_connect)(const char *);
static int (*metadata_status)(const PGconn *);
static int (*metadata_version)(const PGconn *);
static void (*metadata_disconnect)(PGconn *);
static PGresult *(*metadata_exec)(PGconn *, const char *);
static PGresult *(*metadata_params)(PGconn *, const char *, int, const unsigned *, const char *const *, const int *, const int *, int);
static PGresult *(*metadata_prepare)(PGconn *, const char *, const char *, int, const unsigned *);
static PGresult *(*metadata_describe)(PGconn *, const char *);
static PGresult *(*metadata_prepared)(PGconn *, const char *, int, const char *const *, const int *, const int *, int);
static int (*metadata_result)(const PGresult *);
static int (*metadata_row_count)(const PGresult *);
static int (*metadata_column_count)(const PGresult *);
static char *(*metadata_name)(const PGresult *, int);
static unsigned (*metadata_type)(const PGresult *, int);
static unsigned (*metadata_relation)(const PGresult *, int);
static int (*metadata_attribute)(const PGresult *, int);
static int (*metadata_null)(const PGresult *, int, int);
static char *(*metadata_value)(const PGresult *, int, int);
static int (*metadata_parameter_count)(const PGresult *);
static unsigned (*metadata_parameter_type)(const PGresult *, int);
static char *(*metadata_error_field)(const PGresult *, int);
static void (*metadata_clear)(PGresult *);

static void metadata_close(void) {
  if (metadata_db) metadata_disconnect(metadata_db);
}

static bool metadata_load(void) {
  const char *override = getenv("BWF_LIBPQ");
  void *lib = NULL;
  if (override && *override) {
    lib = dlopen(override, RTLD_NOW | RTLD_LOCAL);
  } else {
    const char *paths[] = {"libpq.dylib", "/opt/homebrew/opt/libpq/lib/libpq.dylib",
      "/usr/local/opt/libpq/lib/libpq.dylib", "libpq.so.5"};
    for (size_t i = 0; i < sizeof(paths) / sizeof(*paths) && !lib; ++i) {
      lib = dlopen(paths[i], RTLD_NOW | RTLD_LOCAL);
    }
  }
  if (!lib) return false;
#define PQ_LOAD(ptr, name) if (!(*(void **)(&ptr) = dlsym(lib, #name))) return false
  PQ_LOAD(metadata_connect, PQconnectdb);
  PQ_LOAD(metadata_status, PQstatus);
  PQ_LOAD(metadata_version, PQserverVersion);
  PQ_LOAD(metadata_disconnect, PQfinish);
  PQ_LOAD(metadata_exec, PQexec);
  PQ_LOAD(metadata_params, PQexecParams);
  PQ_LOAD(metadata_prepare, PQprepare);
  PQ_LOAD(metadata_describe, PQdescribePrepared);
  PQ_LOAD(metadata_prepared, PQexecPrepared);
  PQ_LOAD(metadata_result, PQresultStatus);
  PQ_LOAD(metadata_row_count, PQntuples);
  PQ_LOAD(metadata_column_count, PQnfields);
  PQ_LOAD(metadata_name, PQfname);
  PQ_LOAD(metadata_type, PQftype);
  PQ_LOAD(metadata_relation, PQftable);
  PQ_LOAD(metadata_attribute, PQftablecol);
  PQ_LOAD(metadata_null, PQgetisnull);
  PQ_LOAD(metadata_value, PQgetvalue);
  PQ_LOAD(metadata_parameter_count, PQnparams);
  PQ_LOAD(metadata_parameter_type, PQparamtype);
  PQ_LOAD(metadata_error_field, PQresultErrorField);
  PQ_LOAD(metadata_clear, PQclear);
#undef PQ_LOAD
  return true;
}

Term open_connection_run(Env e, Term *fields, IoWork *w) {
  setvbuf(stdout, NULL, _IOLBF, 0);
  if (!metadata_load()) return io_fail(e, 1, "libpq not found; set BWF_LIBPQ");
  const char *url = getenv("DATABASE_URL");
  metadata_db = metadata_connect(url ? url : "");
  atexit(metadata_close);
  if (!metadata_db || metadata_status(metadata_db)) {
    return io_fail(e, 1, "PostgreSQL connection failed; set DATABASE_URL");
  }
  return io_done(e, metadata_version(metadata_db));
}

static bool metadata_ok(PGresult *result) {
  if (!result) return false;
  int status = metadata_result(result);
  return status == 1 || status == 2;
}

static Term metadata_failure(Env e, PGresult *result, bool verbose) {
  const char *state = result ? metadata_error_field(result, 'C') : NULL;
  const char *reason = result && verbose ? metadata_error_field(result, 'M') : NULL;
  char *message = NULL;
  asprintf(&message, "PostgreSQL operation failed (SQLSTATE %s)%s%s",
    state ? state : "unknown", reason ? ": " : "", reason ? reason : "");
  Term failure = io_fail(e, 1, message ? message : "PostgreSQL operation failed");
  free(message);
  if (result) metadata_clear(result);
  return failure;
}

static Term metadata_rows(Env e, PGresult *result) {
  if (!metadata_ok(result)) return metadata_failure(e, result, false);
  Term rows = term_pak(CID(Nil), 0);
  for (int row = metadata_row_count(result) - 1; row >= 0; --row) {
    Term cells = term_pak(CID(Nil), 0);
    for (int col = metadata_column_count(result) - 1; col >= 0; --col) {
      Term cell = term_pak(CID(None), 0);
      if (!metadata_null(result, row, col)) {
        const char *value = metadata_value(result, row, col);
        cell = io_box(e, CID(Some), io_str(e, value, strlen(value)));
      }
      cells = io_node(e, CID(Con), cell, cells);
    }
    rows = io_node(e, CID(Con), cells, rows);
  }
  metadata_clear(result);
  return io_done(e, rows);
}

Term query_run(Env e, Term *fields, IoWork *w) {
  uint64_t bytes;
  char *sql = io_cstr(e, fields[0], &bytes);
  if (io_nul(sql, bytes)) {
    free(sql);
    return io_fail(e, 1, "NUL in TypedSQL statement");
  }
  PGresult *result = metadata_exec(metadata_db, sql);
  free(sql);
  return metadata_rows(e, result);
}

static Term metadata_pop(Env e, Term *tail) {
  Term pair[2];
  spare_free(e, cls_fit(2), ctr_take(e, *tail, 2, pair));
  *tail = pair[1];
  return pair[0];
}

#ifdef CID(prepare)
static Term metadata_shape(Env e, PGresult *result) {
  Term parameters = term_pak(CID(Nil), 0);
  for (int i = metadata_parameter_count(result) - 1; i >= 0; --i) {
    parameters = io_node(e, CID(Con), metadata_parameter_type(result, i), parameters);
  }
  Term columns = term_pak(CID(Nil), 0);
  for (int i = metadata_column_count(result) - 1; i >= 0; --i) {
    const char *label = metadata_name(result, i);
    Term fields[] = {io_str(e, label, strlen(label)), metadata_type(result, i),
      metadata_relation(result, i), (uint32_t)metadata_attribute(result, i)};
    uint64_t at = heap_alloc(e, cls_fit(4));
    for (int j = 0; j < 4; ++j) e.mem[at + j] = io_seal(e, fields[j], CID(Column));
    columns = io_node(e, CID(Con), term_ctr(CID(Column), at), columns);
  }
  metadata_clear(result);
  return io_done(e, io_tup(e, parameters, columns));
}

Term prepare_run(Env e, Term *fields, IoWork *w) {
  uint64_t bytes;
  char *sql = io_cstr(e, fields[0], &bytes);
  bool valid = !io_nul(sql, bytes);
  bool verbose = term_aux(fields[2]) == CID(True);
  unsigned *types = NULL;
  size_t count = 0, capacity = 0;
  Term tail = fields[1];
  while (term_aux(tail) == CID(Con)) {
    if (count == capacity) {
      capacity = capacity ? capacity * 2 : 8;
      types = io_mem(realloc(types, capacity * sizeof(*types)));
    }
    types[count++] = (unsigned)metadata_pop(e, &tail);
  }
  PGresult *result = valid && count <= INT_MAX
    ? metadata_prepare(metadata_db, "bwf", sql, (int)count, types) : NULL;
  free(sql);
  free(types);
  if (!metadata_ok(result)) return metadata_failure(e, result, verbose);
  metadata_clear(result);
  result = metadata_describe(metadata_db, "bwf");
  return metadata_ok(result) ? metadata_shape(e, result) : metadata_failure(e, result, verbose);
}

#endif

static Term metadata_execute(Env e, Term tail, const char *sql, bool valid) {
  char **parameters = NULL;
  size_t count = 0, capacity = 0;
  while (term_aux(tail) == CID(Con)) {
    if (count == capacity) {
      capacity = capacity ? capacity * 2 : 8;
      parameters = io_mem(realloc(parameters, capacity * sizeof(*parameters)));
    }
    Term cell = metadata_pop(e, &tail);
    char *value = NULL;
    if (term_aux(cell) == CID(Some)) {
      Term part;
      spare_free(e, cls_fit(1), ctr_take(e, cell, 1, &part));
      uint64_t length;
      value = io_cstr(e, part, &length);
      if (io_nul(value, length)) valid = false;
    }
    parameters[count++] = value;
  }
  PGresult *result = NULL;
  if (valid && count <= INT_MAX) {
    const char *const *values = (const char *const *)parameters;
    if (!sql) result = metadata_prepared(metadata_db, "bwf", (int)count, values, NULL, NULL, 0);
    else if (count) result = metadata_params(metadata_db, sql, (int)count, NULL, values, NULL, NULL, 0);
    else result = metadata_exec(metadata_db, sql);
  }
  for (size_t index = 0; index < count; ++index) free(parameters[index]);
  free(parameters);
  if (!sql) return metadata_rows(e, result);
  if (!metadata_ok(result)) return metadata_failure(e, result, false);
  const char *value = metadata_row_count(result) && metadata_column_count(result) ? metadata_value(result, 0, 0) : "";
  Term out = io_done(e, io_str(e, value, strlen(value)));
  metadata_clear(result);
  return out;
}

Term prepared_run(Env e, Term *fields, IoWork *w) {
  return metadata_execute(e, fields[0], NULL, true);
}

Term first_cell_run(Env e, Term *fields, IoWork *w) {
  uint64_t length;
  char *sql = io_cstr(e, fields[0], &length);
  Term out = metadata_execute(e, fields[1], sql, !io_nul(sql, length));
  free(sql);
  return out;
}

#ifdef CID(load_fixtures)
static Term load_fixtures_run(Env e, Term *fields, IoWork *w) {
  uint64_t length;
  char *sql = io_cstr(e, fields[0], &length);
  PGresult *result = io_nul(sql, length) ? NULL : metadata_exec(metadata_db, sql);
  // PGRES_EMPTY_QUERY also covers the commented starter.
  bool ok = result && (metadata_result(result) == 0 || metadata_ok(result));
  if (!ok) {
    const char *position = result ? metadata_error_field(result, 'P') : NULL;
    long offset = position ? strtol(position, NULL, 10) : 0;
    unsigned line = 1;
    for (const unsigned char *p = (unsigned char *)sql; *p && offset > 1; ++p) {
      if ((*p & 0xc0) != 0x80) --offset;
      if (*p == '\n') ++line;
    }
    if (position) fprintf(stderr, "Fixtures.sql:%u\n", line);
    else fprintf(stderr, "Fixtures.sql failed\n");
    free(sql);
    return metadata_failure(e, result, true);
  }
  free(sql);
  metadata_clear(result);
  return io_done(e, term_pak(CID(Unit), 0));
}
#endif

static void __attribute__((constructor)) metadata_register(void) {
#ifdef CID(load_fixtures)
  io_eff(CID(load_fixtures), load_fixtures_run);
#endif
  io_eff(CID(open_connection), open_connection_run);
#ifdef CID(query)
  io_eff(CID(query), query_run);
#endif
#ifdef CID(prepare)
  io_eff(CID(prepare), prepare_run);
#endif
#ifdef CID(prepared)
  io_eff(CID(prepared), prepared_run);
#endif
#ifdef CID(first_cell)
  io_eff(CID(first_cell), first_cell_run);
#endif
}
